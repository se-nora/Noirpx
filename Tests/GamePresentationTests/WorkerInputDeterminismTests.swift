import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Determinism tests for the worker input path that are expressible without
/// AppleHost (which is an Xcode-app-only target and cannot be imported by
/// SwiftPM tests). These drive the pure-Swift `TickCommandQueue` and a
/// `CaveRun` with the same tick loop shape the worker uses, comparing
/// `SimulationSnapshot.digest` sequences tick by tick.
final class WorkerInputDeterminismTests: XCTestCase {

    // MARK: - TickCommandQueue

    func testTickCommandQueueAppliesAtTargetTick() {
        var queue = TickCommandQueue<Int>()

        queue.enqueue(10, targetTick: 1)
        queue.enqueue(20, targetTick: 2)
        queue.enqueue(30, targetTick: 3)

        XCTAssertEqual(queue.drain(upToTick: 1), [10])
        XCTAssertEqual(queue.drain(upToTick: 2), [20])
        XCTAssertEqual(queue.drain(upToTick: 3), [30])
        XCTAssertTrue(queue.isEmpty)
    }

    func testTickCommandQueueFIFOWithinSameTick() {
        var queue = TickCommandQueue<String>()

        queue.enqueue("A", targetTick: 5)
        queue.enqueue("B", targetTick: 5)
        queue.enqueue("C", targetTick: 5)

        XCTAssertEqual(queue.drain(upToTick: 5), ["A", "B", "C"])
    }

    func testTickCommandQueueOutOfOrderEnqueue() {
        var queue = TickCommandQueue<String>()

        queue.enqueue("tick3", targetTick: 3)
        queue.enqueue("tick1", targetTick: 1)
        queue.enqueue("tick2", targetTick: 2)

        // Due commands drain in enqueue order, not tick order.
        XCTAssertEqual(queue.drain(upToTick: 2), ["tick1", "tick2"])
        XCTAssertEqual(queue.drain(upToTick: 3), ["tick3"])
    }

    func testTickCommandQueueKeepsFutureCommands() {
        var queue = TickCommandQueue<Int>()
        queue.enqueue(1, targetTick: 10)

        XCTAssertEqual(queue.drain(upToTick: 9), [])
        XCTAssertEqual(queue.count, 1)
        XCTAssertEqual(queue.drain(upToTick: 10), [1])
    }

    // MARK: - Determinism replay

    /// One recorded tick of input for the trace replay.
    private struct TraceEntry {
        var horizontal: Int
        var jump: Bool
        var heldJump: Bool
        var paintCell: CellPosition?
        var paintMaterial: Material
        var castHeld: Bool
        var castAim: CellPosition?
        var wandSlotDelta: Int
    }

    /// Applies one recorded tick of input to `run`/`wandController` and advances,
    /// mirroring the worker's `advanceRun` ordering: held cast start/tick/stop,
    /// spawn pending casts, held paint, wand slot delta, then advance.
    private func step(
        _ entry: TraceEntry,
        run: inout CaveRun,
        wandController: inout WandController
    ) throws {
        var heldInput = HeldInput()
        heldInput.setPaintHeld(entry.paintCell != nil, cell: entry.paintCell)
        heldInput.setCastHeld(entry.castHeld)

        let isCasting = !wandController.isIdle
        if heldInput.shouldAttemptCast(isCasting: isCasting) {
            _ = wandController.tryStartCast()
        }
        let pendingCasts = wandController.tick()
        if heldInput.shouldStopCast(isCasting: isCasting) {
            wandController.cancelCast()
        }
        if let aim = entry.castAim, !pendingCasts.isEmpty {
            let origin = CellPosition(
                x: run.character.position.x + FixtureCharacter.width / 2,
                y: run.character.position.y + FixtureCharacter.height / 2
            )
            for pending in pendingCasts {
                run.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
            }
        }

        for (cell, material) in heldInput.paintThisTick(material: entry.paintMaterial, activeChunks: nil) {
            try? run.paint(material, at: cell)
        }

        if entry.wandSlotDelta != 0 {
            wandController.cycleActiveSlot(entry.wandSlotDelta)
        }

        try run.advance(
            horizontal: entry.horizontal,
            jump: entry.jump,
            heldJump: entry.heldJump,
            activeChunks: nil
        )
    }

    func testWorkerInputDeterminism() throws {
        let seed: UInt64 = DailyWorld.seed
        let width = 256
        let height = 128
        let totalTicks = 200

        // Build a deterministic trace.
        var trace: [TraceEntry] = []
        var paintHeld = false
        var castHeld = false
        for tick in 0..<totalTicks {
            if tick % 10 == 0 {
                paintHeld = true
            } else if tick % 10 == 5 {
                paintHeld = false
            }
            if tick % 30 == 0 {
                castHeld = true
            } else if tick % 30 == 15 {
                castHeld = false
            }
            trace.append(TraceEntry(
                horizontal: 0,
                jump: false,
                heldJump: false,
                paintCell: paintHeld ? CellPosition(x: 100 + (tick % 50), y: 64) : nil,
                paintMaterial: .sand,
                castHeld: castHeld,
                castAim: castHeld ? CellPosition(x: 150, y: 60) : nil,
                wandSlotDelta: (tick % 40 == 0 && tick > 0) ? 1 : 0
            ))
        }

        // Reference pass. CaveRun init advances once → tick = 1.
        var referenceRun = try CaveRun(seed: seed, width: width, height: height, level: 1)
        var referenceWand = WandController()
        var referenceDigests: [UInt64] = []
        referenceDigests.append(referenceRun.simulation.snapshot.digest) // tick 1
        for entry in trace {
            try step(entry, run: &referenceRun, wandController: &referenceWand)
            referenceDigests.append(referenceRun.simulation.snapshot.digest)
        }

        // Replay pass with the same seed and trace.
        var replayRun = try CaveRun(seed: seed, width: width, height: height, level: 1)
        var replayWand = WandController()
        var replayDigests: [UInt64] = []
        replayDigests.append(replayRun.simulation.snapshot.digest)
        for entry in trace {
            try step(entry, run: &replayRun, wandController: &replayWand)
            replayDigests.append(replayRun.simulation.snapshot.digest)
        }

        XCTAssertEqual(referenceDigests.count, replayDigests.count)
        for (index, pair) in zip(referenceDigests, replayDigests).enumerated() {
            XCTAssertEqual(pair.0, pair.1, "Digest mismatch at tick \(index)")
        }
        // After N trace entries (each 1 advance), tick = 1 + N.
        XCTAssertEqual(replayRun.currentTick, UInt64(totalTicks) + 1)
    }

    func testDeterminismSensitivity() throws {
        let seed: UInt64 = DailyWorld.seed
        let width = 128
        let height = 64
        let totalTicks = 50

        var run1 = try CaveRun(seed: seed, width: width, height: height, level: 1)
        var wand1 = WandController()
        for tick in 0..<totalTicks {
            let entry = TraceEntry(
                horizontal: 0,
                jump: false,
                heldJump: false,
                paintCell: tick == 25 ? CellPosition(x: 50, y: 30) : nil,
                paintMaterial: .sand,
                castHeld: false,
                castAim: nil,
                wandSlotDelta: 0
            )
            try step(entry, run: &run1, wandController: &wand1)
        }

        var run2 = try CaveRun(seed: seed, width: width, height: height, level: 1)
        var wand2 = WandController()
        for _ in 0..<totalTicks {
            let entry = TraceEntry(
                horizontal: 0,
                jump: false,
                heldJump: false,
                paintCell: nil,
                paintMaterial: .sand,
                castHeld: false,
                castAim: nil,
                wandSlotDelta: 0
            )
            try step(entry, run: &run2, wandController: &wand2)
        }

        XCTAssertNotEqual(
            run1.simulation.snapshot.digest,
            run2.simulation.snapshot.digest,
            "An extra paint must change the digest"
        )
    }

    // MARK: - Starting wand cast path (regression: cast initiation → spawn)

    /// Ticks `controller` until its sequence ends in the recharge and returns the
    /// casts of the slots still to fire; a starting wand holds one to three spells.
    private func finishSequence(_ controller: inout WandController) -> [WandController.PendingCast] {
        var casts: [WandController.PendingCast] = []
        for _ in 0..<200 {
            guard case .casting = controller.castState else { return casts }
            casts += controller.tick()
        }
        XCTFail("the sequence never ended: \(controller.castState)")
        return casts
    }

    /// Exercises the full cast initiation path with the seed-derived starting wand:
    /// held cast → tryStartCast → tick → pending casts → castSpell → spawn.
    /// Verifies projectile spawns, recharge applies, and multiple casts work.
    func testStartingWandCastSpawnsProjectileWithCooldown() throws {
        let seed: UInt64 = DailyWorld.seed
        let run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        let wand = run.activeWand

        // The generated wand's first spell determines the test's spell behavior.
        guard let firstSpell = wand.slots.first, let spellBlueprint = firstSpell?.blueprint else {
            XCTFail("Generated wand must have at least one spell in slot 0")
            return
        }
        let spellManaCost = spellBlueprint.manaCost
        let wandRechargeTime = wand.rechargeTimeTicks

        // Build a WandController with the same wand and full mana (mirrors applyNewRun).
        var wandController = WandController(
            wand: wand,
            manaPool: ManaPool(
                maximum: wand.manaMax,
                regenerationPerTick: wand.manaRegenPerTick,
                startingMana: wand.manaMax
            )
        )

        // Origin = character center; aim 6 cells to the right (distance > 0 so spawnProjectile succeeds).
        let origin = CellPosition(
            x: run.character.position.x + FixtureCharacter.width / 2,
            y: run.character.position.y + FixtureCharacter.height / 2
        )
        let aim = CellPosition(x: origin.x + FixtureCharacter.width + 1, y: origin.y)

        // --- First cast: held=true, not casting ---
        var heldInput = HeldInput()
        heldInput.setCastHeld(true)

        let isCasting = !wandController.isIdle
        XCTAssertTrue(heldInput.shouldAttemptCast(isCasting: isCasting), "Should attempt cast when held & idle")

        let startResult = wandController.tryStartCast()
        XCTAssertEqual(startResult, .started, "tryStartCast should start a sequence")

        let pendingCasts = wandController.tick()
        XCTAssertFalse(pendingCasts.isEmpty, "Should have pending casts after tryStartCast+tick")

        // Spawn the pending cast (mirrors SimulationWorker.advanceRun).
        var runCopy = run
        for pending in pendingCasts {
            let projectileId = runCopy.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
            XCTAssertNotEqual(projectileId, 0, "Projectile should spawn when aim differs from origin")
        }

        // Mana should be deducted (spell's mana cost). Regen happens at start of tick but mana was at max,
        // so no regen occurs on first tick. Mana = manaMax - spellManaCost.
        let expectedManaAfterFirstCast = wand.manaMax &- spellManaCost
        XCTAssertEqual(wandController.manaPool.current, expectedManaAfterFirstCast, "Mana should be deducted by \(spellBlueprint.id) cost (\(spellManaCost)); no regen on first tick (was at max)")

        for pending in finishSequence(&wandController) {
            let projectileId = runCopy.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
            XCTAssertNotEqual(projectileId, 0, "Every spell of the sequence should spawn")
        }

        // After the last spell fires, wand should be recharging (wand's rechargeTimeTicks).
        if case .recharging(let remaining) = wandController.castState {
            let remainingInt = Int(remaining)
            XCTAssertEqual(remainingInt, wandRechargeTime, "Recharge should be \(wandRechargeTime) ticks (wand recharge)")
        } else {
            XCTFail("Expected recharging state after cast, got \(wandController.castState)")
        }

        // --- Second cast attempt while on cooldown ---
        heldInput.setCastHeld(true)
        let isCasting2 = !wandController.isIdle
        XCTAssertFalse(heldInput.shouldAttemptCast(isCasting: isCasting2), "Should not attempt cast while casting")

        let startResult2 = wandController.tryStartCast()
        if case .onCooldown(let ticksRemaining) = startResult2 {
            XCTAssertGreaterThan(ticksRemaining, 0, "Should report cooldown with ticks remaining")
        } else {
            XCTFail("Expected onCooldown, got \(startResult2)")
        }

        // --- Tick through wand recharge and cast again ---
        for _ in 0..<wandRechargeTime {
            _ = wandController.tick()
        }
        XCTAssertTrue(wandController.isIdle, "Should be idle after wand recharge expires")
        // A spell's own cooldown can outlast the recharge.
        for _ in 0..<(wand.slots.compactMap { $0?.blueprint.cooldownTicks }.max() ?? 0) {
            _ = wandController.tick()
        }

        // Third cast: should work again (multiple casts work).
        heldInput.setCastHeld(true)
        let isCasting3 = !wandController.isIdle
        XCTAssertTrue(heldInput.shouldAttemptCast(isCasting: isCasting3))

        let startResult3 = wandController.tryStartCast()
        XCTAssertEqual(startResult3, .started, "Second sequence should start after cooldown")

        let pendingCasts3 = wandController.tick()
        XCTAssertFalse(pendingCasts3.isEmpty, "Second sequence should have pending casts")

        for pending in pendingCasts3 {
            let projectileId = runCopy.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
            XCTAssertNotEqual(projectileId, 0, "Second sequence should also spawn a projectile")
        }
    }

    /// Cast aim equal to origin must not spawn (distance == 0 guard in spawnProjectile).
    func testFireboltCastSameOriginAndAimDoesNotSpawn() throws {
        let seed: UInt64 = DailyWorld.seed
        let run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        let wand = run.activeWand

        var wandController = WandController(
            wand: wand,
            manaPool: ManaPool(
                maximum: wand.manaMax,
                regenerationPerTick: wand.manaRegenPerTick,
                startingMana: wand.manaMax
            )
        )

        let origin = CellPosition(
            x: run.character.position.x + FixtureCharacter.width / 2,
            y: run.character.position.y + FixtureCharacter.height / 2
        )
        // Aim == origin: distance == 0 → spawnProjectile returns 0.
        let aim = origin

        var heldInput = HeldInput()
        heldInput.setCastHeld(true)
        _ = wandController.tryStartCast()
        let pendingCasts = wandController.tick()

        var runCopy = run
        for pending in pendingCasts {
            let projectileId = runCopy.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
            XCTAssertEqual(projectileId, 0, "Aim equal to origin must not spawn a projectile")
        }
    }

    /// A fresh run-control swap (restart/newRun) must start at tick 1 (after
    /// the init advance) and reproduce the same initial digest for the same seed.
    func testRunControlProducesBaseline() throws {
        let seed: UInt64 = DailyWorld.seed

        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        let initialDigest = run.simulation.snapshot.digest
        // run.currentTick == 1 after init
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        }
        // 1 + 10 = 11
        XCTAssertEqual(run.currentTick, 11)

        let freshRun = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        XCTAssertEqual(freshRun.currentTick, 1, "New run starts at tick 1 (after init advance)")
        XCTAssertEqual(freshRun.seed, seed, "New run preserves the seed")
        XCTAssertEqual(freshRun.simulation.snapshot.digest, initialDigest, "Same seed reproduces the baseline digest")
    }

    // MARK: - Cast spawn regression tests (for firebolt-cast-not-spawning fix)

    /// Verifies that a held cast spawns a projectile in the same tick when
    /// the wand controller state machine fires. This mirrors the worker's
    /// advanceRun flow: tryStartCast → tick → pendingCasts → castSpell.
    func testHeldCastSpawnsProjectileSameTick() throws {
        let seed: UInt64 = DailyWorld.seed
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        let wand = run.activeWand

        var wandController = WandController(
            wand: wand,
            manaPool: ManaPool(
                maximum: wand.manaMax,
                regenerationPerTick: wand.manaRegenPerTick,
                startingMana: wand.manaMax
            )
        )

        let origin = CellPosition(
            x: run.character.position.x + FixtureCharacter.width / 2,
            y: run.character.position.y + FixtureCharacter.height / 2
        )
        let aim = CellPosition(x: origin.x + FixtureCharacter.width + 1, y: origin.y)

        // held=true, not casting → tryStartCast should start sequence
        var heldInput = HeldInput()
        heldInput.setCastHeld(true)

        let isCasting = !wandController.isIdle
        XCTAssertTrue(heldInput.shouldAttemptCast(isCasting: isCasting))

        let startResult = wandController.tryStartCast()
        XCTAssertEqual(startResult, .started)

        let pendingCasts = wandController.tick()
        XCTAssertFalse(pendingCasts.isEmpty)

        // Spawn on the live run (mirrors fixed advanceRun order: re-fetch then spawn)
        for pending in pendingCasts {
            let projectileId = run.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
            XCTAssertNotEqual(projectileId, 0, "Projectile should spawn when aim differs from origin")
        }

        // Projectile persisted into run snapshot
        XCTAssertEqual(run.simulation.snapshot.projectiles.count, 1, "Exactly one projectile in snapshot after spawn")
        let proj = run.simulation.snapshot.projectiles[0]
        XCTAssertEqual(proj.cell, origin, "Projectile origin cell matches character center")
    }

    /// A cast through the worker's path (start, tick, spawn on the run,
    /// advance) flies well clear of the character in an app-sized world for
    /// every starting wand seed, instead of expiring beside the body.
    func testWorkerCastFliesClearOfCharacter() throws {
        for seed in DailyWorld.seeds {
            var run = try CaveRun(seed: seed, width: 1024, height: 512, level: 1)
            let wand = run.activeWand
            var wandController = WandController(
                wand: wand,
                manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                                   startingMana: wand.manaMax),
                seed: seed, wandIndex: 0)
            // The seed's own starting spell, cast into a carved open pocket
            // tall enough for gravity spells to drop while crossing it. The carving
            // spans ticks: one tick applies `maxSpellCommandsPerTick` commands.
            let origin = CellPosition(
                x: run.character.position.x + FixtureCharacter.width / 2,
                y: run.character.position.y + FixtureCharacter.height / 2)
            run.mutateSimulation { simulation in
                for dx in 1...60 {
                    for dy in -12...6 { simulation.set(.empty, at: CellPosition(x: origin.x + dx, y: origin.y + dy)) }
                }
            }

            XCTAssertEqual(wandController.tryStartCast(), .started, "seed \(seed)")
            let pending = wandController.tick()
            XCTAssertFalse(pending.isEmpty, "seed \(seed)")
            for cast in pending {
                XCTAssertNotEqual(run.castSpell(blueprint: cast.blueprint, origin: origin,
                                                toward: CellPosition(x: origin.x + 200, y: origin.y)), 0)
            }
            var farthest = 0
            for _ in 0..<40 {
                try run.advance(horizontal: 0, jump: false)
                guard let projectile = run.simulation.snapshot.projectiles.first else { break }
                farthest = max(farthest, projectile.cell.x - origin.x)
                if farthest >= 30 { break }
            }
            XCTAssertGreaterThanOrEqual(farthest, 30, "seed \(seed): cast must fly clear of the character")
        }
    }

    /// Verifies that held cast state persists across consumeTransient()-style
    /// input reads: two frames with castHeld=true and one tick between them
    /// yields exactly one projectile per slot (no double-spawn), and recharge matches the generated wand.
    func testHeldCastPersistsAcrossConsumeTransient() throws {
        let seed: UInt64 = DailyWorld.seed
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        let wand = run.activeWand

        // The generated wand's first spell determines the test's spell behavior.
        guard let firstSpell = wand.slots.first, firstSpell?.blueprint != nil else {
            XCTFail("Generated wand must have at least one spell in slot 0")
            return
        }
        let wandRechargeTime = wand.rechargeTimeTicks

        var wandController = WandController(
            wand: wand,
            manaPool: ManaPool(
                maximum: wand.manaMax,
                regenerationPerTick: wand.manaRegenPerTick,
                startingMana: wand.manaMax
            )
        )

        let origin = CellPosition(
            x: run.character.position.x + FixtureCharacter.width / 2,
            y: run.character.position.y + FixtureCharacter.height / 2
        )
        let aim = CellPosition(x: origin.x + FixtureCharacter.width + 1, y: origin.y)

        var heldInput = HeldInput()
        heldInput.setCastHeld(true)

        // Frame 1: held=true, not casting → tryStartCast
        var isCasting = !wandController.isIdle
        XCTAssertTrue(heldInput.shouldAttemptCast(isCasting: isCasting))
        _ = wandController.tryStartCast()

        // Tick 1 (worker processes first frame's input): fires spell
        let pendingCasts1 = wandController.tick()
        XCTAssertFalse(pendingCasts1.isEmpty)
        for pending in pendingCasts1 {
            _ = run.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
        }

        // Held through the rest of the sequence: the later slots fire once each.
        let laterCasts = finishSequence(&wandController)
        for pending in laterCasts {
            _ = run.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
        }

        // Next frame: held still true, now recharging → should NOT attempt
        isCasting = !wandController.isIdle
        XCTAssertFalse(heldInput.shouldAttemptCast(isCasting: isCasting))
        let startResult = wandController.tryStartCast()
        if case .onCooldown(let ticks) = startResult {
            XCTAssertEqual(ticks, wandRechargeTime, "Cooldown should be \(wandRechargeTime) ticks (wand recharge)")
        } else {
            XCTFail("Expected onCooldown, got \(startResult)")
        }

        // The tick for that frame: no new pending casts
        let pendingCasts2 = wandController.tick()
        XCTAssertTrue(pendingCasts2.isEmpty, "No new projectiles while recharging")

        // One projectile per slot that fired
        let spellCount = wand.slots.compactMap { $0 }.count
        XCTAssertEqual(pendingCasts1.count, 1)
        XCTAssertLessThanOrEqual(1 + laterCasts.count, spellCount)
        XCTAssertEqual(run.simulation.snapshot.projectiles.count, 1 + laterCasts.count,
                       "Exactly one projectile per fired slot (no double-spawn)")

        // Wand state is recharging(wandRechargeTime - 1) — first tick after sequence end shows wandRechargeTime,
        // then tick() decrements to wandRechargeTime - 1.
        if case .recharging(let remaining) = wandController.castState {
            let remainingInt = Int(remaining)
            XCTAssertEqual(remainingInt, wandRechargeTime - 1, "Expected recharging(\(wandRechargeTime - 1))")
        } else {
            XCTFail("Expected recharging(\(wandRechargeTime - 1)), got \(wandController.castState)")
        }
    }
}

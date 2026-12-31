import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Resumes decoded runs and compares them tick by tick against unsaved controls.
final class SaveResumeTests: XCTestCase {
    private let codec = SaveCodec()

    /// Save/restore does not persist presentation-only sidecars (blast flash,
    /// projectiles, debris). Strip them before comparing snapshots across a
    /// round-trip so the comparison reflects persisted simulation state only.
    private func persistedState(_ snapshot: SimulationSnapshot) -> SimulationSnapshot {
        SimulationSnapshot(
            tick: snapshot.tick,
            seed: snapshot.seed,
            randomState: snapshot.randomState,
            chunks: snapshot.fullChunks,
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [],
            debris: [],
            rigidBodies: []
        )
    }

    private func assertRunMatches(_ decoded: BeaconRun, _ control: BeaconRun, tick: UInt64,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(persistedState(decoded.simulation.snapshot),
                       persistedState(control.simulation.snapshot), file: file, line: line)
        XCTAssertEqual(decoded.simulation.snapshot.digest, control.simulation.snapshot.digest,
                       file: file, line: line)
        // Beacon saves do not persist fallStartY; compare the other fields.
        XCTAssertEqual(decoded.character.position, control.character.position, file: file, line: line)
        XCTAssertEqual(decoded.character.grounded, control.character.grounded, file: file, line: line)
        XCTAssertEqual(decoded.character.verticalVelocity, control.character.verticalVelocity, file: file, line: line)
        XCTAssertEqual(decoded.character.verticalRemainder, control.character.verticalRemainder, file: file, line: line)
        XCTAssertEqual(decoded.character.lastLandingImpactVelocity, control.character.lastLandingImpactVelocity, file: file, line: line)
        XCTAssertEqual(decoded.character.levitationEnergy, control.character.levitationEnergy, file: file, line: line)
        XCTAssertEqual(decoded.warden, control.warden, file: file, line: line)
        XCTAssertEqual(decoded.collected, control.collected, file: file, line: line)
        XCTAssertEqual(decoded.outcome, control.outcome, file: file, line: line)
        XCTAssertEqual(decoded.facing, control.facing, file: file, line: line)
        XCTAssertEqual(decoded.pulseCooldown, control.pulseCooldown, file: file, line: line)
        XCTAssertEqual(decoded.pulseFlash, control.pulseFlash, file: file, line: line)
        XCTAssertEqual(decoded.pulseFlashRemaining, control.pulseFlashRemaining, file: file, line: line)
        XCTAssertEqual(decoded.health, control.health, file: file, line: line)
        XCTAssertEqual(decoded.damageCooldown, control.damageCooldown, file: file, line: line)
        XCTAssertEqual(decoded.lastDamageSource, control.lastDamageSource, file: file, line: line)
        XCTAssertEqual(decoded.ventCooling, control.ventCooling, file: file, line: line)
        XCTAssertEqual(decoded.simulation.snapshot.tick, tick, file: file, line: line)
    }

    private func assertCommandsResume() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        for _ in 0..<3 { try run.advance(horizontal: 0, jump: false) }
        try run.paint(.sand, at: .init(x: 80, y: 8))
        try run.paint(.empty, at: .init(x: 80, y: 8))
        try run.paint(.water, at: .init(x: 81, y: 8))
        var decoded = try codec.decode(try codec.encode(run))
        XCTAssertEqual(decoded.simulation.pendingCommands.map { $0.material },
                       [.sand, .empty, .water])
        var control = run
        try decoded.advance(horizontal: 0, jump: false)
        try control.advance(horizontal: 0, jump: false)
        assertRunMatches(decoded, control, tick: 4)
        // Water accelerates from rest; sand at (80,8) was painted then erased.
        XCTAssertEqual(try decoded.simulation.snapshot.material(at: .init(x: 80, y: 8)), .empty)
        XCTAssertEqual(try decoded.simulation.snapshot.motionState(at: .init(x: 81, y: 8)).velocityYQ8, -128)
        // A save taken mid-acceleration must resume with the same motion.
        var midFall = try codec.decode(try codec.encode(decoded))
        try midFall.advance(horizontal: 0, jump: false)
        try control.advance(horizontal: 0, jump: false)
        assertRunMatches(midFall, control, tick: 5)
        XCTAssertEqual(try midFall.simulation.snapshot.material(at: .init(x: 81, y: 7)), .water)
    }

    private func assertTerminal(_ outcome: BeaconRun.Outcome, file: StaticString = #filePath,
                                line: UInt = #line) throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        switch outcome {
        case .won:
            var jumpedGap = false
            var jumpedSand = false
            for _ in 0..<300 where run.outcome == .playing {
                let x = run.character.position.x
                let gap = !jumpedGap && x >= run.course.gap.lowerBound - 5 && run.character.grounded
                let sand = !jumpedSand && x >= run.course.sand.lowerBound - 5 && run.character.grounded
                if gap { jumpedGap = true }
                if sand { jumpedSand = true }
                try run.advance(horizontal: 1, jump: gap || sand, pulse: x >= run.course.ventX.lowerBound)
            }
        case .fell:
            for _ in 0..<150 where run.outcome == .playing {
                try run.advance(horizontal: 1, jump: false)
            }
        case .exhausted:
            var jumped = false
            for _ in 0..<300 where run.outcome == .playing && run.character.position.x < 90 {
                let x = run.character.position.x
                let jump = !jumped && x >= run.course.gap.lowerBound - 5 && run.character.grounded
                if jump { jumped = true }
                try run.advance(horizontal: 1, jump: jump, pulse: x > 48 && x < 80)
            }
            for _ in 0..<12 { try run.advance(horizontal: 1, jump: false) }
            for _ in 0..<500 where run.outcome == .playing {
                try run.advance(horizontal: 0, jump: false)
            }
        case .playing:
            break
        }
        XCTAssertEqual(run.outcome, outcome, file: file, line: line)
        let snapshot = run.simulation.snapshot
        var decoded = try codec.decode(try codec.encode(run))
        assertRunMatches(decoded, run, tick: snapshot.tick, file: file, line: line)
        try decoded.advance(horizontal: 1, jump: true, pulse: true)
        try run.advance(horizontal: 1, jump: true, pulse: true)
        try decoded.paint(.solid, at: .init(x: 0, y: 30))
        try run.paint(.solid, at: .init(x: 0, y: 30))
        assertRunMatches(decoded, run, tick: run.simulation.snapshot.tick, file: file, line: line)
    }

    func testResumeMatchesControlAcrossSixtyTicksWithoutRegion() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        var control = try BeaconRun(seed: DailyWorld.seed)
        var jumpedGap = false
        for tick in 0..<40 {
            let x = run.character.position.x
            let jump = !jumpedGap && x >= run.course.gap.lowerBound - 5 && run.character.grounded
            if jump { jumpedGap = true }
            let inputs = (horizontal: tick % 3 == 0 ? 1 : 0, jump: jump, pulse: tick == 20)
            try run.advance(horizontal: inputs.horizontal, jump: inputs.jump, pulse: inputs.pulse)
            try control.advance(horizontal: inputs.horizontal, jump: inputs.jump, pulse: inputs.pulse)
        }
        XCTAssertEqual(run.simulation.snapshot, control.simulation.snapshot)
        var decoded = try codec.decode(try codec.encode(run))
        for tick in 41...100 {
            let x = control.character.position.x
            let jump = x >= run.course.gap.lowerBound - 5 && control.character.grounded
                && tick % 7 == 0
            let inputs = (horizontal: tick % 3 == 0 ? 1 : 0, jump: jump, pulse: tick == 60)
            try decoded.advance(horizontal: inputs.horizontal, jump: inputs.jump, pulse: inputs.pulse)
            try control.advance(horizontal: inputs.horizontal, jump: inputs.jump, pulse: inputs.pulse)
            assertRunMatches(decoded, control, tick: UInt64(tick))
        }
    }

    func testResumeMatchesControlWithNonNilActiveChunks() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        var control = try BeaconRun(seed: DailyWorld.seed)
        var jumpedGap = false
        for tick in 0..<40 {
            let x = run.character.position.x
            let jump = !jumpedGap && x >= run.course.gap.lowerBound - 5 && run.character.grounded
            if jump { jumpedGap = true }
            let region = ChunkRegion(
                x: (x - 200 / 2 - 128)...(x + 200 / 2 + 128), y: -4...12
            )
            try run.advance(horizontal: tick % 3 == 0 ? 1 : 0, jump: jump, activeChunks: region)
            try control.advance(horizontal: tick % 3 == 0 ? 1 : 0, jump: jump, activeChunks: region)
        }
        XCTAssertEqual(run.simulation.snapshot, control.simulation.snapshot)
        var decoded = try codec.decode(try codec.encode(run))
        for tick in 41...100 {
            let x = control.character.position.x
            let region = ChunkRegion(
                x: (x - 200 / 2 - 128)...(x + 200 / 2 + 128), y: -4...12
            )
            try decoded.advance(horizontal: tick % 3 == 0 ? 1 : 0, jump: false,
                                pulse: tick == 60, activeChunks: region)
            try control.advance(horizontal: tick % 3 == 0 ? 1 : 0, jump: false,
                                pulse: tick == 60, activeChunks: region)
            assertRunMatches(decoded, control, tick: UInt64(tick))
        }
    }

    func testResumeAppliesQueuedCommandsOnTheSameTicksAsControl() throws {
        try assertCommandsResume()
    }

    func testTerminalRunsRoundTripAndStayFrozen() throws {
        try assertTerminal(.won)
        try assertTerminal(.fell)
        try assertTerminal(.exhausted)
    }

    // MARK: - v4 Save/Resume deterministic replay (CaveRun)

    /// Test input payload for driving a CaveRun.
    private struct TestInput {
        let horizontal: Int
        let jump: Bool
    }

    /// Creates a WandController for `run.wands[index]` seeded from run seed + index.
    private func makeWandController(for run: CaveRun, wandIndex: Int) -> WandController {
        let wand = run.wands[wandIndex]
        return WandController(wand: wand, manaPool: ManaPool(),
                              seed: run.seed, wandIndex: wandIndex)
    }

    /// Captures runtime state from all wand controllers.
    private func captureWandRuntime(controllers: [WandController]) -> [WandController.WandRuntimeState] {
        controllers.map { $0.saveRuntimeState() }
    }

    /// Restores runtime state onto controllers (same order as wands).
    private func restoreWandRuntime(controllers: inout [WandController], runtimes: [WandController.WandRuntimeState]) {
        for (index, runtime) in runtimes.enumerated() where index < controllers.count {
            controllers[index].restoreRuntimeState(runtime)
        }
    }

    /// Advances a CaveRun + its wand controllers through `inputs`, keyed by tick.
    /// Returns the run and controllers after all inputs are applied.
    private func advanceWithControllers(
        run: inout CaveRun,
        controllers: inout [WandController],
        inputs: [(tick: UInt64, input: TestInput)]
    ) throws {
        for (_, input) in inputs {
            try run.advance(horizontal: input.horizontal, jump: input.jump)
            for i in controllers.indices {
                _ = controllers[i].tick()
            }
        }
    }

    /// Compares decoded vs control run field-by-field plus digests at a given tick.
    private func assertRunMatches(
        _ decoded: CaveRun, _ control: CaveRun,
        tick: UInt64,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        // Core digests
        XCTAssertEqual(decoded.sessionDigest, control.sessionDigest,
                       "sessionDigest mismatch at tick \(tick)", file: file, line: line)
        XCTAssertEqual(decoded.simulation.snapshot.digest, control.simulation.snapshot.digest,
                       "snapshot digest mismatch at tick \(tick)", file: file, line: line)
        // Character state
        XCTAssertEqual(decoded.character.position, control.character.position, file: file, line: line)
        XCTAssertEqual(decoded.character.grounded, control.character.grounded, file: file, line: line)
        XCTAssertEqual(decoded.character.verticalVelocity, control.character.verticalVelocity, file: file, line: line)
        XCTAssertEqual(decoded.character.verticalRemainder, control.character.verticalRemainder, file: file, line: line)
        XCTAssertEqual(decoded.character.lastLandingImpactVelocity, control.character.lastLandingImpactVelocity,
                       file: file, line: line)
        XCTAssertEqual(decoded.character.levitationEnergy, control.character.levitationEnergy, file: file, line: line)
        // Session fields
        XCTAssertEqual(decoded.outcome, control.outcome, file: file, line: line)
        XCTAssertEqual(decoded.health, control.health, file: file, line: line)
        XCTAssertEqual(decoded.lastDamageCause, control.lastDamageCause, file: file, line: line)
        // Progression
        XCTAssertEqual(decoded.level, control.level, file: file, line: line)
        XCTAssertEqual(decoded.biomeName, control.biomeName, file: file, line: line)
        XCTAssertEqual(decoded.runGold, control.runGold, file: file, line: line)
        XCTAssertEqual(decoded.runKills, control.runKills, file: file, line: line)
        XCTAssertEqual(decoded.runStartTick, control.runStartTick, file: file, line: line)
        XCTAssertEqual(decoded.causeOfDeath, control.causeOfDeath, file: file, line: line)
        XCTAssertEqual(decoded.healthThousandths, control.healthThousandths, file: file, line: line)
        XCTAssertEqual(decoded.creatures.map(\.bitePauseRemaining), control.creatures.map(\.bitePauseRemaining),
                       file: file, line: line)
        XCTAssertEqual(decoded.fallLimit, control.fallLimit, file: file, line: line)
        XCTAssertEqual(decoded.nextCreatureId, control.nextCreatureId, file: file, line: line)
        XCTAssertEqual(decoded.activePerks, control.activePerks, file: file, line: line)
        // Wand loadout
        XCTAssertEqual(decoded.wands.count, control.wands.count, file: file, line: line)
        for (dw, cw) in zip(decoded.wands, control.wands) {
            XCTAssertEqual(dw.slots.count, cw.slots.count, file: file, line: line)
            for (ds, cs) in zip(dw.slots, cw.slots) {
                XCTAssertEqual(ds?.blueprint.id, cs?.blueprint.id, file: file, line: line)
                XCTAssertEqual(ds?.cooldownRemaining, cs?.cooldownRemaining, file: file, line: line)
                XCTAssertEqual(ds?.modifierApplied, cs?.modifierApplied, file: file, line: line)
            }
            XCTAssertEqual(dw.activeSlotIndex, cw.activeSlotIndex, file: file, line: line)
            XCTAssertEqual(dw.manaMax, cw.manaMax, file: file, line: line)
            XCTAssertEqual(dw.manaRegenPerTick, cw.manaRegenPerTick, file: file, line: line)
            XCTAssertEqual(dw.castDelayTicks, cw.castDelayTicks, file: file, line: line)
            XCTAssertEqual(dw.rechargeTimeTicks, cw.rechargeTimeTicks, file: file, line: line)
            XCTAssertEqual(dw.spreadDegrees, cw.spreadDegrees, file: file, line: line)
        }
        // Flask
        XCTAssertEqual(decoded.flask.capacity, control.flask.capacity, file: file, line: line)
        XCTAssertEqual(decoded.flask.orderedContents.count, control.flask.orderedContents.count, file: file, line: line)
        for (dc, cc) in zip(decoded.flask.orderedContents, control.flask.orderedContents) {
            XCTAssertEqual(dc.key, cc.key, file: file, line: line)
            XCTAssertEqual(dc.value, cc.value, file: file, line: line)
        }
        // Tick
        XCTAssertEqual(decoded.simulation.snapshot.tick, tick, file: file, line: line)
    }

    /// Compares wand controller runtime states pairwise.
    private func assertWandRuntimesMatch(
        _ decoded: [WandController.WandRuntimeState],
        _ control: [WandController.WandRuntimeState],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(decoded.count, control.count, "wand runtime count mismatch", file: file, line: line)
        for (dc, cc) in zip(decoded, control) {
            XCTAssertEqual(dc.manaCurrent, cc.manaCurrent, "manaCurrent mismatch", file: file, line: line)
            XCTAssertEqual(dc.cooldowns, cc.cooldowns, "cooldowns mismatch", file: file, line: line)
            XCTAssertEqual(dc.castState, cc.castState, "castState mismatch", file: file, line: line)
            XCTAssertEqual(dc.nextSlotIndex, cc.nextSlotIndex, "nextSlotIndex mismatch", file: file, line: line)
            XCTAssertEqual(dc.rngState, cc.rngState, "rngState mismatch", file: file, line: line)
            XCTAssertEqual(dc.modifierQueue, cc.modifierQueue, "modifierQueue mismatch", file: file, line: line)
            XCTAssertEqual(dc.pendingAimOffsets, cc.pendingAimOffsets, "pendingAimOffsets mismatch", file: file, line: line)
        }
    }

    // MARK: - Full run save/resume determinism (200 ticks)

    /// Advance 200 ticks with realistic activity, save at tick 201 (init advances once),
    /// restore, advance 200 more with identical inputs, assert sessionDigest equals control
    /// at every tick 202..401.
    func testFullRunResumeDeterministic() throws {
        let seed: UInt64 = DailyWorld.seed
        var control = try CaveRun(seed: seed)
        var decoded: CaveRun!
        let controllers: [WandController] = control.wands.indices.map { makeWandController(for: control, wandIndex: $0) }

        // Build a realistic 200-tick input sequence (movement, jumps)
        var inputs: [(tick: UInt64, input: TestInput)] = []
        for tick in 1...200 {
            let horizontal = tick % 5 == 0 ? 1 : (tick % 7 == 0 ? -1 : 0)
            let jump = tick % 11 == 0
            inputs.append((tick: UInt64(tick), input: TestInput(horizontal: horizontal, jump: jump)))
        }

        // Advance control for 200 ticks (init starts at tick 1, so ends at tick 201)
        var ctrlControllers = controllers
        try advanceWithControllers(run: &control, controllers: &ctrlControllers, inputs: inputs)

        // A save holds no jump press that still waits for the ground, so the
        // control continues without one too.
        control.character.clearJumpBuffer()

        // Save at tick 201
        let wandRuntime = captureWandRuntime(controllers: ctrlControllers)
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: wandRuntime))

        // Decode and restore
        let codec = SaveCodec()
        let bytes = try codec.encodeRun(state)
        let decodedState = try codec.decodeRun(bytes)
        decoded = try CaveRun.restore(from: decodedState)

        // Restore wand runtime on new controllers
        var decControllers = decoded.wands.indices.map { makeWandController(for: decoded, wandIndex: $0) }
        restoreWandRuntime(controllers: &decControllers, runtimes: wandRuntime)

        // Assert state matches right after restore (tick 201)
        assertRunMatches(decoded, control, tick: 201)
        assertWandRuntimesMatch(decControllers.map { $0.saveRuntimeState() },
                                ctrlControllers.map { $0.saveRuntimeState() })

        // Advance both another 200 ticks with identical inputs, asserting each tick
        // If both runs die at same tick, stop advancing and verify final state matches.
        var bothDead = false
        for tick in 202...401 {
            let horizontal = tick % 5 == 0 ? 1 : (tick % 7 == 0 ? -1 : 0)
            let jump = tick % 11 == 0
            let input = TestInput(horizontal: horizontal, jump: jump)
            try advanceWithControllers(run: &decoded, controllers: &decControllers, inputs: [(tick: UInt64(tick), input: input)])
            try advanceWithControllers(run: &control, controllers: &ctrlControllers, inputs: [(tick: UInt64(tick), input: input)])

            // If both runs are terminal, verify final state and stop
            if decoded.outcome != .playing && control.outcome != .playing {
                assertRunMatches(decoded, control, tick: UInt64(tick))
                bothDead = true
                break
            }

            assertRunMatches(decoded, control, tick: UInt64(tick))
        }

        // If loop completed without both dying, that's also valid (both still playing at tick 401)
        if !bothDead {
            // Final assertion at tick 401 already done in last loop iteration
        }
    }

    // MARK: - Resume after level transition

    /// Save a level-1 run (noSanctuary), restore, mark both levelComplete,
    /// transition both to level 2 via nextLevel, and assert post-transition determinism.
    /// A level-2 save restored directly is covered by `testLevelTwoSaveRestoresSameWorld`.
    func testResumeAfterLevelTransition() throws {
        let seed: UInt64 = DailyWorld.seed
        var control = try CaveRun(seed: seed, modifiers: .noSanctuary)
        var controllers = control.wands.indices.map { makeWandController(for: control, wandIndex: $0) }

        // Advance control 50 ticks with varied inputs to build non-trivial state
        for tick in 1...50 {
            let horizontal = tick % 5 == 0 ? 1 : (tick % 7 == 0 ? -1 : 0)
            let jump = tick % 11 == 0
            let input = TestInput(horizontal: horizontal, jump: jump)
            try advanceWithControllers(run: &control, controllers: &controllers, inputs: [(tick: UInt64(tick), input: input)])
        }

        // Save and restore the level-1 run
        let wandRuntime = captureWandRuntime(controllers: controllers)
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: wandRuntime))
        let codec = SaveCodec()
        let bytes = try codec.encodeRun(state)
        let decodedState = try codec.decodeRun(bytes)
        var decoded = try CaveRun.restore(from: decodedState)

        // Restore wand runtime
        var decControllers = decoded.wands.indices.map { makeWandController(for: decoded, wandIndex: $0) }
        restoreWandRuntime(controllers: &decControllers, runtimes: wandRuntime)

        // Verify level/biome/goal/fallLimit post-load (level 1 restore is correct)
        XCTAssertEqual(decoded.level, control.level, "level mismatch after restore")
        XCTAssertEqual(decoded.biomeName, control.biomeName, "biome mismatch after restore")
        XCTAssertEqual(decoded.world.goal, control.world.goal, "goal mismatch after restore")
        XCTAssertEqual(decoded.fallLimit, control.fallLimit, "fallLimit mismatch after restore")

        // Both runs now transition to level 2 (no sanctuary)
        control.levelComplete = true
        decoded.levelComplete = true
        let controlNext = try XCTUnwrap(control.nextLevel(unlockedSpellIds: []))
        let decodedNext = try XCTUnwrap(decoded.nextLevel(unlockedSpellIds: []))

        var ctrlL2 = controlNext
        var decL2 = decodedNext

        var ctrlL2Controllers = ctrlL2.wands.indices.map { makeWandController(for: ctrlL2, wandIndex: $0) }
        var decL2Controllers = decL2.wands.indices.map { makeWandController(for: decL2, wandIndex: $0) }

        // Verify post-transition level/biome/goal match
        XCTAssertEqual(decL2.level, ctrlL2.level, "level 2 mismatch after nextLevel")
        XCTAssertEqual(decL2.biomeName, ctrlL2.biomeName, "biome 2 mismatch after nextLevel")
        XCTAssertEqual(decL2.world.goal, ctrlL2.world.goal, "goal 2 mismatch after nextLevel")
        XCTAssertEqual(decL2.fallLimit, ctrlL2.fallLimit, "fallLimit 2 mismatch after nextLevel")

        // Resume deterministically for 30 ticks on level 2
        for _ in 1...30 {
            try decL2.advance(horizontal: 0, jump: false)
            try ctrlL2.advance(horizontal: 0, jump: false)
            for i in decL2Controllers.indices { _ = decL2Controllers[i].tick() }
            for i in ctrlL2Controllers.indices { _ = ctrlL2Controllers[i].tick() }
            assertRunMatches(decL2, ctrlL2, tick: ctrlL2.simulation.snapshot.tick)
        }
        assertWandRuntimesMatch(decL2Controllers.map { $0.saveRuntimeState() },
                                ctrlL2Controllers.map { $0.saveRuntimeState() })
    }

    // MARK: - Level 2 save/restore world identity

    /// Saving a level-2 run and restoring it must regenerate the same world and goal.
    /// `CaveRun.init` mixes the seed with the level index for level >= 2, so `restore`
    /// must apply the identical mix or the restored world diverges.
    func testLevelTwoSaveRestoresSameWorld() throws {
        let seed: UInt64 = DailyWorld.seed
        // Reach level 2 without the sanctuary detour.
        var level1 = try CaveRun(seed: seed, modifiers: .noSanctuary)
        level1.levelComplete = true
        var control = try XCTUnwrap(level1.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(control.level, 2, "expected level 2")
        var controllers = control.wands.indices.map { makeWandController(for: control, wandIndex: $0) }

        // Advance a few ticks so the level-2 world is non-trivial.
        for _ in 0..<20 {
            try control.advance(horizontal: 0, jump: false)
            for i in controllers.indices { _ = controllers[i].tick() }
        }

        // Save and restore the level-2 run.
        let wandRuntime = captureWandRuntime(controllers: controllers)
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: wandRuntime))
        let codec = SaveCodec()
        let bytes = try codec.encodeRun(state)
        let decodedState = try codec.decodeRun(bytes)
        var decoded = try CaveRun.restore(from: decodedState)

        // World identity must survive a level-2 restore.
        XCTAssertEqual(decoded.level, control.level, "level mismatch")
        XCTAssertEqual(decoded.biomeName, control.biomeName, "biome mismatch")
        XCTAssertEqual(decoded.world.goal, control.world.goal, "goal mismatch after level-2 restore")
        XCTAssertEqual(decoded.fallLimit, control.fallLimit, "fallLimit mismatch")
        XCTAssertEqual(decoded.sessionDigest, control.sessionDigest, "sessionDigest mismatch after restore")
        XCTAssertEqual(decoded.simulation.snapshot.digest, control.simulation.snapshot.digest,
                       "snapshot digest mismatch after restore")

        // Resume deterministically.
        var decControllers = decoded.wands.indices.map { makeWandController(for: decoded, wandIndex: $0) }
        restoreWandRuntime(controllers: &decControllers, runtimes: wandRuntime)
        for _ in 0..<20 {
            try decoded.advance(horizontal: 0, jump: false)
            try control.advance(horizontal: 0, jump: false)
            for i in decControllers.indices { _ = decControllers[i].tick() }
            for i in controllers.indices { _ = controllers[i].tick() }
            assertRunMatches(decoded, control, tick: control.simulation.snapshot.tick)
        }
    }

    // MARK: - Resume with wand cooldowns

    /// Save mid-cooldown on active wand + secondary wand, load, verify cooldowns tick down
    /// identically, wand RNG state matches.
    func testResumeWithWandCooldowns() throws {
        let seed: UInt64 = DailyWorld.seed
        var control = try CaveRun(seed: seed)
        var controllers = control.wands.indices.map { makeWandController(for: control, wandIndex: $0) }

        // Start casts on both wands to put them mid-cooldown / mid-sequence
        // Wand 0: firebolt (slot 0), wand 1: ice_shard (slot 0)
        _ = controllers[0].tryStartCast()
        _ = controllers[1].tryStartCast()
        // Tick a few times to advance cast state machine and consume RNG
        for _ in 0..<5 {
            try control.advance(horizontal: 0, jump: false)
            for i in controllers.indices { _ = controllers[i].tick() }
        }

        // Capture wand runtime mid-cooldown
        let wandRuntime = captureWandRuntime(controllers: controllers)
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: wandRuntime))
        let codec = SaveCodec()
        let bytes = try codec.encodeRun(state)
        let decodedState = try codec.decodeRun(bytes)
        var decoded = try CaveRun.restore(from: decodedState)

        // Restore wand runtime on new controllers
        var decControllers = decoded.wands.indices.map { makeWandController(for: decoded, wandIndex: $0) }
        restoreWandRuntime(controllers: &decControllers, runtimes: wandRuntime)

        // Verify wand runtime matches immediately after restore
        assertWandRuntimesMatch(decControllers.map { $0.saveRuntimeState() },
                                controllers.map { $0.saveRuntimeState() })

        // Advance both 20 ticks, cooldowns should tick down identically
        for _ in 0..<20 {
            try decoded.advance(horizontal: 0, jump: false)
            try control.advance(horizontal: 0, jump: false)
            for i in decControllers.indices { _ = decControllers[i].tick() }
            for i in controllers.indices { _ = controllers[i].tick() }
        }
        assertWandRuntimesMatch(decControllers.map { $0.saveRuntimeState() },
                                controllers.map { $0.saveRuntimeState() })
        assertRunMatches(decoded, control, tick: control.simulation.snapshot.tick)
    }

    // MARK: - Resume with creatures and hazards

    /// Save with alive creatures, biome hazards, worm excavation totals; load; verify all
    /// fields match and creatures continue deterministically.
    func testResumeWithCreaturesAndHazards() throws {
        let seed: UInt64 = DailyWorld.seed
        var control = try CaveRun(seed: seed)
        var controllers = control.wands.indices.map { makeWandController(for: control, wandIndex: $0) }

        // Spawn some creatures directly for deterministic test setup
        _ = control.addCreature(kind: .crawler, at: CellPosition(x: 10, y: 10), direction: 1)
        _ = control.addCreature(kind: .scuttler, at: CellPosition(x: 20, y: 15), direction: -1)

        // Advance 60 ticks so creatures act, hazards fall, worms may excavate
        for _ in 0..<60 {
            try control.advance(horizontal: 1, jump: false)
            for i in controllers.indices { _ = controllers[i].tick() }
        }

        // Save
        let wandRuntime = captureWandRuntime(controllers: controllers)
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: wandRuntime))
        let codec = SaveCodec()
        let bytes = try codec.encodeRun(state)
        let decodedState = try codec.decodeRun(bytes)
        var decoded = try CaveRun.restore(from: decodedState)

        // Restore wand runtime
        var decControllers = decoded.wands.indices.map { makeWandController(for: decoded, wandIndex: $0) }
        restoreWandRuntime(controllers: &decControllers, runtimes: wandRuntime)

        // Verify creature and hazard fields match post-load
        XCTAssertEqual(decoded.creatures.count, control.creatures.count, "creature count mismatch after restore")
        for (dc, cc) in zip(decoded.creatures.sorted { $0.id < $1.id },
                           control.creatures.sorted { $0.id < $1.id }) {
            XCTAssertEqual(dc.id, cc.id)
            XCTAssertEqual(dc.kind, cc.kind)
            XCTAssertEqual(dc.position, cc.position)
            XCTAssertEqual(dc.health, cc.health)
            XCTAssertEqual(dc.state, cc.state)
            XCTAssertEqual(dc.direction, cc.direction)
        }
        XCTAssertEqual(decoded.biomeHazards.count, control.biomeHazards.count, "hazard count mismatch after restore")
        XCTAssertEqual(decoded.globalExcavatedCells, control.globalExcavatedCells, "excavation total mismatch")
        XCTAssertEqual(decoded.nextCreatureId, control.nextCreatureId, "nextCreatureId mismatch")

        // Resume deterministically for 40 ticks
        for _ in 1...40 {
            try decoded.advance(horizontal: 0, jump: false)
            try control.advance(horizontal: 0, jump: false)
            for i in decControllers.indices { _ = decControllers[i].tick() }
            for i in controllers.indices { _ = controllers[i].tick() }
            assertRunMatches(decoded, control, tick: control.simulation.snapshot.tick)
        }
        assertWandRuntimesMatch(decControllers.map { $0.saveRuntimeState() },
                                controllers.map { $0.saveRuntimeState() })
    }

    // MARK: - Damage state resume

    /// Save and restore through the canonical codec.
    private func roundTrip(_ run: CaveRun) throws -> CaveRun {
        let controllers = run.wands.indices.map { makeWandController(for: run, wandIndex: $0) }
        let wandRuntime = captureWandRuntime(controllers: controllers)
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntime))
        let codec = SaveCodec()
        return try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(state)))
    }

    func testBitePauseSurvivesRestore() throws {
        var control = try CaveRun(seed: DailyWorld.seed)
        _ = control.addCreature(kind: .crawler, at: control.character.position)
        try control.advance(horizontal: 0, jump: false)
        XCTAssertEqual(control.creatures.last?.bitePauseRemaining, 20)

        var restored = try roundTrip(control)
        XCTAssertEqual(restored.creatures.map(\.bitePauseRemaining), control.creatures.map(\.bitePauseRemaining))

        // The first bite landed above; the next is due 20 ticks later. Only the
        // added crawler is held on the player, so it alone bites.
        let biter = control.creatures.count - 1
        for tick in 1...25 {
            let anchor = control.character.position
            control.testMutateCreature(at: biter) { $0.position = anchor }
            restored.testMutateCreature(at: biter) { $0.position = anchor }
            let controlBefore = control.healthThousandths
            let restoredBefore = restored.healthThousandths
            try control.advance(horizontal: 0, jump: false)
            try restored.advance(horizontal: 0, jump: false)
            let expectedDrop = tick == 20 ? 6_000 : 0
            XCTAssertEqual(controlBefore - control.healthThousandths, expectedDrop, "control tick \(tick)")
            XCTAssertEqual(restoredBefore - restored.healthThousandths, expectedDrop, "restored tick \(tick)")
        }
    }

    func testHazardHealthSurvivesRestore() throws {
        var control = try CaveRun(seed: DailyWorld.seed)
        let origin = control.character.position
        for offset in 0..<FixtureCharacter.width {
            try control.paint(.lava, at: CellPosition(x: origin.x + offset, y: origin.y + 1))
            try control.paint(.fire, at: CellPosition(x: origin.x + offset, y: origin.y + 3))
        }
        for _ in 0..<5 {
            try control.advance(horizontal: 0, jump: false)
        }
        XCTAssertLessThan(control.healthThousandths, 100_000)
        XCTAssertEqual(control.outcome, .playing)

        var restored = try roundTrip(control)
        let healthAtRestore = control.healthThousandths
        XCTAssertEqual(restored.healthThousandths, healthAtRestore)

        for tick in 1...20 {
            try control.advance(horizontal: 0, jump: false)
            try restored.advance(horizontal: 0, jump: false)
            XCTAssertEqual(restored.healthThousandths, control.healthThousandths, "tick \(tick)")
            XCTAssertEqual(restored.sessionDigest, control.sessionDigest, "tick \(tick)")
        }
        XCTAssertLessThan(restored.healthThousandths, healthAtRestore)
        XCTAssertEqual(restored.outcome, .playing)
    }

    // MARK: - Terminal outcome resume

    /// Save a .died run, load, verify outcome stays .died, advance() early-returns, no mutation.
    /// Fire is painted under the character body each tick to force death reliably.
    func testTerminalOutcomeResume() throws {
        let seed: UInt64 = DailyWorld.seed
        var control = try CaveRun(seed: seed)
        var controllers = control.wands.indices.map { makeWandController(for: control, wandIndex: $0) }

        // Paint fire under the character body each tick to force death reliably.
        for _ in 0..<200 where control.outcome == .playing {
            let p = control.character.position
            for y in p.y..<(p.y + FixtureCharacter.height) {
                for x in p.x..<(p.x + FixtureCharacter.width) {
                    try control.paint(.fire, at: CellPosition(x: x, y: y))
                }
            }
            try control.advance(horizontal: 0, jump: false)
            for i in controllers.indices { _ = controllers[i].tick() }
        }
        guard control.outcome == .died else { throw XCTSkip("Could not reach died outcome via fire") }

        let diedTick = control.simulation.snapshot.tick
        let diedCause = control.causeOfDeath

        // Save the died run
        let wandRuntime = captureWandRuntime(controllers: controllers)
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: wandRuntime))
        let codec = SaveCodec()
        let bytes = try codec.encodeRun(state)
        let decodedState = try codec.decodeRun(bytes)
        var decoded = try CaveRun.restore(from: decodedState)

        // Restore wand runtime
        var decControllers = decoded.wands.indices.map { makeWandController(for: decoded, wandIndex: $0) }
        restoreWandRuntime(controllers: &decControllers, runtimes: wandRuntime)

        // Verify terminal outcome preserved
        XCTAssertEqual(decoded.outcome, .died, "outcome should be .died after restore")
        XCTAssertEqual(decoded.causeOfDeath, diedCause, "causeOfDeath should match after restore")
        XCTAssertEqual(decoded.simulation.snapshot.tick, diedTick, "tick should match after restore")

        // advance() on decoded should early-return (no state mutation)
        let prePos = decoded.character.position
        let preHealth = decoded.health
        try decoded.advance(horizontal: 1, jump: true)
        XCTAssertEqual(decoded.character.position, prePos, "character position should not change after died")
        XCTAssertEqual(decoded.health, preHealth, "health should not change after died")
        XCTAssertEqual(decoded.outcome, .died, "outcome should stay .died after advance")

        // Control also stays died on further advance
        try control.advance(horizontal: 1, jump: true)
        XCTAssertEqual(control.outcome, .died, "control outcome should stay .died")
        assertRunMatches(decoded, control, tick: control.simulation.snapshot.tick)
    }

    // MARK: - Run save, restore and replay

    /// Encodes a run (`makeSaveState(wandRuntime:)` + `encodeRun`), checks the run header bytes,
    /// decodes and restores it with `decodeRun` + `CaveRun.restore(from:)`, then advances: the digest
    /// changes after one advance, and two independent restores of the same save stay identical. Older
    /// format versions are rejected by `decodeRun` (see `SaveCodecTests.testV3RejectedByCanonicalRunDecoder`).
    func testRunSaveRestoreReplayIsDeterministic() throws {
        // Create a save blob using the run encoder path (non-deprecated API)
        let codec = SaveCodec()
        var run = try CaveRun(seed: DailyWorld.seed)
        var controllers = run.wands.indices.map { makeWandController(for: run, wandIndex: $0) }
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
            for i in controllers.indices { _ = controllers[i].tick() }
        }

        // Encode via makeSaveState + encodeRun (non-deprecated)
        let wandRuntime = captureWandRuntime(controllers: controllers)
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntime))
        let runBytes = try codec.encodeRun(state)
        // Verify the run format version in the header, little-endian u16: bytes[4]=11, bytes[5]=0
        XCTAssertEqual(runBytes[4], 11, "run format major version byte")
        XCTAssertEqual(runBytes[5], 0, "run format minor version byte")

        // Decode the blob into RunSaveState
        let decodedState = try codec.decodeRun(runBytes)

        // Restore into a CaveRun
        var restored = try CaveRun.restore(from: decodedState)

        // Create controllers for the restored run
        var restoredControllers = restored.wands.indices.map { makeWandController(for: restored, wandIndex: $0) }
        restoreWandRuntime(controllers: &restoredControllers, runtimes: wandRuntime)

        // Verify no crash and deterministic advance from load point
        let preDigest = restored.simulation.snapshot.digest
        try restored.advance(horizontal: 1, jump: false)
        for i in restoredControllers.indices { _ = restoredControllers[i].tick() }
        let postDigest = restored.simulation.snapshot.digest
        XCTAssertNotEqual(preDigest, postDigest, "digest should advance after restore")

        // Deterministic: same seed + same inputs => same result
        var restored2 = try CaveRun.restore(from: decodedState)
        var controllers2 = restored2.wands.indices.map { makeWandController(for: restored2, wandIndex: $0) }
        restoreWandRuntime(controllers: &controllers2, runtimes: wandRuntime)
        try restored2.advance(horizontal: 1, jump: false)
        for i in controllers2.indices { _ = controllers2[i].tick() }
        XCTAssertEqual(restored2.simulation.snapshot.digest, postDigest, "save/resume should be deterministic from load point")
    }
}
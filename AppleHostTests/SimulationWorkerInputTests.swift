import XCTest
import GamePresentation
import InputAdapters
import SimulationCore
@testable import Noirpx

/// The worker's tick reads the `InputSnapshot` it consumed, on a worker whose
/// thread is never started, driven by `pump(steps:)`. Movement reaches the
/// core through `characterInput`, held paint through `BrushAction.held`, held
/// cast through `HeldCastRule`, and one-shot actions only through the
/// `SimulationCommand` queue.
final class SimulationWorkerInputTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed

    /// A started run with one published tick and a viewport around the
    /// character (the cave run clips paint to the chunks around it).
    private func startedWorker(streamed: Bool, craftAnywhere: Bool = false,
                               startingRunCache: StartingRunCache? = hostTestStartingRunCache) -> SimulationWorker {
        let worker = SimulationWorker(startingRunCache: startingRunCache)
        if craftAnywhere { worker.grantCraftAnywhere() }
        let start: Noirpx.SimulationCommand = streamed
            ? .newStreamedRun(seed: Self.seed, start: .spawnPad)
            : .newRun(seed: Self.seed, modifiers: .none)
        worker.enqueueRunStart(start)
        worker.pump(steps: 1)
        worker.writeViewport(FixtureViewport(drawableWidth: 1600, drawableHeight: 900,
                                             center: worker.readFront().character.cameraCenter))
        return worker
    }

    /// A snapshot whose `horizontal` is `horizontal` as given: assigning
    /// after init skips the initializer's clamp.
    private func raw(_ horizontal: Int8, jump: Bool = false, heldJump: Bool = false) -> InputSnapshot {
        var snapshot = InputSnapshot(heldJump: heldJump, jump: jump)
        snapshot.horizontal = horizontal
        return snapshot
    }

    /// Single ticks until the character stands on the ground (at most 300).
    private func settle(_ worker: SimulationWorker) {
        for _ in 0..<300 where !worker.readFront().character.grounded {
            worker.pump(steps: 1)
        }
        XCTAssertTrue(worker.readFront().character.grounded, "the character never landed")
    }

    /// An empty cell above the character's head.
    private func airCell(in worker: SimulationWorker) throws -> CellPosition? {
        let position = worker.readFront().character.position
        let cell = CellPosition(x: position.x, y: position.y + FixtureCharacter.height + 4)
        let material = try worker.readFront().snapshot.material(at: cell)
        guard material != .solid else {
            XCTFail("the cell above the character is already solid")
            return nil
        }
        return cell
    }

    /// The character and the world before and after each of four ticks with
    /// `horizontal`, on a new worker that first walked four ticks the other way.
    /// A start may stand beside a wall: she then has room on the side she turns
    /// to, and four cells do not take her off the start's floor.
    private func walk(_ horizontal: Int8, streamed: Bool) -> [(character: FixtureCharacter, digest: UInt64)] {
        // No starting run cache: the callers compare two runs of the same inputs.
        let worker = startedWorker(streamed: streamed, startingRunCache: nil)
        worker.writeInput(raw(horizontal > 0 ? -1 : 1))
        worker.pump(steps: 4)
        worker.writeInput(raw(horizontal))
        return (0...4).map { tick in
            if tick > 0 { worker.pump(steps: 1) }
            let front = worker.readFront()
            return (front.character, front.snapshot.digest)
        }
    }

    /// Each direction has to move the character by itself: beside a wall, two
    /// runs that both stand still are equal too.
    private func assertOutOfRangeHorizontalMovesAsUnitStep(streamed: Bool) {
        for (outOfRange, unit) in [(Int8(5), Int8(1)), (Int8(-5), Int8(-1))] {
            let rawWalk = walk(outOfRange, streamed: streamed)
            let unitWalk = walk(unit, streamed: streamed)
            for (tick, (rawState, unitState)) in zip(rawWalk, unitWalk).enumerated() {
                XCTAssertEqual(rawState.character, unitState.character, "horizontal \(outOfRange), tick \(tick)")
                XCTAssertEqual(rawState.digest, unitState.digest, "horizontal \(outOfRange), tick \(tick)")
            }
            let distance = unitWalk[4].character.position.x - unitWalk[0].character.position.x
            XCTAssertEqual(distance.signum(), Int(unit), "horizontal \(unit) moved her \(distance) cells")
        }
    }

    func testInputSlotKeepsRawHorizontal() {
        let slot = InputSlot()
        for horizontal: Int8 in [5, -5] {
            slot.write(raw(horizontal))
            XCTAssertEqual(slot.consumeTransient().horizontal, horizontal)
        }
    }

    /// Characterization: passes on the old path too; the no-clamp rule is
    /// checked by grep.
    func testOutOfRangeHorizontalMovesAsUnitStepInACaveRun() {
        assertOutOfRangeHorizontalMovesAsUnitStep(streamed: false)
    }

    /// Characterization: passes on the old path too; the no-clamp rule is
    /// checked by grep.
    func testOutOfRangeHorizontalMovesAsUnitStepInAStreamedRun() {
        assertOutOfRangeHorizontalMovesAsUnitStep(streamed: true)
    }

    func testJumpPressFiresOnceFromOneWrite() {
        let worker = startedWorker(streamed: false)
        settle(worker)
        worker.writeInput(raw(0, jump: true))
        worker.pump(steps: 1)
        XCTAssertFalse(worker.readFront().character.grounded, "the press jumps")
        for _ in 0..<200 where !worker.readFront().character.grounded {
            worker.pump(steps: 1)
        }
        XCTAssertTrue(worker.readFront().character.grounded, "the character never landed after the jump")
        for tick in 0..<10 {
            worker.pump(steps: 1)
            XCTAssertTrue(worker.readFront().character.grounded, "jumped again \(tick + 1) ticks after landing")
        }
    }

    func testHeldJumpPersistsWithoutRewrite() {
        let worker = startedWorker(streamed: false)
        settle(worker)
        let settledEnergy = worker.readFront().levitationEnergy
        worker.writeInput(raw(0, jump: true, heldJump: true))
        var lowestEnergy = settledEnergy
        for _ in 0..<60 {
            worker.pump(steps: 1)
            lowestEnergy = min(lowestEnergy, worker.readFront().levitationEnergy)
        }
        XCTAssertLessThan(lowestEnergy, settledEnergy, "held jump levitates on ticks after the one write")
    }

    func testCommandsAndHeldCastStillApply() throws {
        let painter = startedWorker(streamed: false)
        let cell = try XCTUnwrap(airCell(in: painter))
        painter.enqueueCommand(.paint(at: cell, material: .solid), targetTick: painter.readFront().totalSteps + 1)
        painter.pump(steps: 1)
        XCTAssertEqual(try painter.readFront().snapshot.material(at: cell), .solid, "the paint command applies")

        let generation = painter.runGenerationForTesting
        painter.enqueueRunStart(.restart(newSeed: false))
        painter.pump(steps: 1)
        XCTAssertGreaterThan(painter.runGenerationForTesting, generation, "the restart command applies")

        func lowestMana(castHeld: Bool) -> Int {
            // No starting run cache: the test compares two runs of the same inputs.
            let worker = startedWorker(streamed: false, startingRunCache: nil)
            let position = worker.readFront().character.position
            worker.writeInput(InputSnapshot(castHeld: castHeld,
                                            castAim: CellPosition(x: position.x + 40, y: position.y + 10),
                                            castPressed: castHeld))
            var lowest = worker.readFront().mana
            for _ in 0..<10 {
                worker.pump(steps: 1)
                lowest = min(lowest, worker.readFront().mana)
            }
            return lowest
        }
        XCTAssertLessThan(lowestMana(castHeld: true), lowestMana(castHeld: false), "held cast spends mana")
    }

    /// The worker ignores the snapshot's one-shot arrays, `wandSlotDelta` and
    /// `runControl`: those actions reach it only through the command queue.
    func testWorkerDoesNotApplySnapshotArrays() throws {
        let worker = startedWorker(streamed: false)
        let cell = try XCTUnwrap(airCell(in: worker))
        let before = worker.readFront()
        let generation = worker.runGenerationForTesting
        worker.writeInput(InputSnapshot(
            paintClicks: [InputSnapshot.PaintClick(cell: cell, material: .solid)],
            wandSlotDelta: 1,
            runControl: .restart(newSeed: false)
        ))
        worker.pump(steps: 3)
        let after = worker.readFront()
        XCTAssertNotEqual(try after.snapshot.material(at: cell), .solid, "paintClicks is not applied")
        XCTAssertEqual(after.activeWand.activeSlotIndex, before.activeWand.activeSlotIndex,
                       "wandSlotDelta is not applied")
        XCTAssertEqual(after.nextWandSlotIndex, before.nextWandSlotIndex, "wandSlotDelta is not applied")
        XCTAssertEqual(worker.runGenerationForTesting, generation, "runControl is not applied")
    }

    // MARK: - Cast edges

    /// A started run whose wand holds firebolts in slots 0 and 1 and nothing
    /// else, so a cast is still `.casting` after its first tick.
    private func fireboltWorker(streamed: Bool,
                                startingRunCache: StartingRunCache? = hostTestStartingRunCache) throws -> SimulationWorker {
        let worker = startedWorker(streamed: streamed, startingRunCache: startingRunCache)
        var controller = try XCTUnwrap(worker.wandControllerForTesting)
        XCTAssertGreaterThanOrEqual(controller.wand.capacity, 2)
        let firebolt = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"]))
        for slot in controller.wand.slots.indices {
            if slot < 2 { controller.setSpell(firebolt, at: slot) } else { controller.clearSlot(slot) }
        }
        worker.wandControllerForTesting = controller
        XCTAssertTrue(controller.isIdle)
        return worker
    }

    private func castInput(on worker: SimulationWorker, held: Bool, pressed: Bool) -> InputSnapshot {
        let position = worker.readFront().character.position
        return InputSnapshot(castHeld: held, castAim: CellPosition(x: position.x + 40, y: position.y + 10),
                             castPressed: pressed)
    }

    private func isCasting(_ worker: SimulationWorker) throws -> Bool {
        if case .casting = try XCTUnwrap(worker.wandControllerForTesting).castState { return true }
        return false
    }

    private func isRecharging(_ worker: SimulationWorker) throws -> Bool {
        if case .recharging = try XCTUnwrap(worker.wandControllerForTesting).castState { return true }
        return false
    }

    /// 60 ticks outlast the recharge and the firebolt's cooldown, so a press
    /// that stayed set would start a second cast.
    func testCastTapStartsExactlyOneCast() throws {
        for streamed in [false, true] {
            let worker = try fireboltWorker(streamed: streamed)
            worker.writeInput(castInput(on: worker, held: false, pressed: true))
            var starts = 0
            var wasIdle = true
            for _ in 0..<60 {
                worker.pump(steps: 1)
                if wasIdle, try isCasting(worker) { starts += 1 }
                wasIdle = try XCTUnwrap(worker.wandControllerForTesting).isIdle
            }
            XCTAssertEqual(starts, 1, "streamed: \(streamed)")
            XCTAssertTrue(wasIdle, "the wand could cast again, streamed: \(streamed)")
        }
    }

    func testReleasingHeldCastCancelsTheSequence() throws {
        for streamed in [false, true] {
            let worker = try fireboltWorker(streamed: streamed)
            worker.writeInput(castInput(on: worker, held: true, pressed: true))
            worker.pump(steps: 1)
            XCTAssertTrue(try isCasting(worker), "streamed: \(streamed)")
            worker.writeInput(castInput(on: worker, held: false, pressed: false))
            worker.pump(steps: 1)
            XCTAssertTrue(try isRecharging(worker), "streamed: \(streamed)")
        }
    }

    /// The controller after three ticks of a Cave Run.
    private func controllerAfterThreeTicks(frozen: Bool, casts: Bool) throws -> WandController {
        // No starting run cache: the caller compares two runs of the same inputs.
        let worker = try fireboltWorker(streamed: false, startingRunCache: nil)
        if frozen {
            var run = try XCTUnwrap(worker.caveRunForTesting)
            XCTAssertTrue(run.applyPlayerStatus(
                StatusEffect(status: .frozen, remainingTicks: 600, source: .materialIce, potency: 0)))
            worker.caveRunForTesting = run
        }
        if casts { worker.writeInput(castInput(on: worker, held: true, pressed: true)) }
        worker.pump(steps: 3)
        XCTAssertEqual(try XCTUnwrap(worker.caveRunForTesting).playerAttackBlocked, frozen)
        return try XCTUnwrap(worker.wandControllerForTesting)
    }

    func testBlockedAttackStartsNoCastInACaveRun() throws {
        let blocked = try controllerAfterThreeTicks(frozen: true, casts: true)
        let blockedIdle = try controllerAfterThreeTicks(frozen: true, casts: false)
        let unblocked = try controllerAfterThreeTicks(frozen: false, casts: true)
        XCTAssertEqual(blocked, blockedIdle, "a frozen player starts no cast")
        XCTAssertFalse(unblocked.isIdle, "the same input casts when nothing blocks it")
    }

    // MARK: - Queue and snapshot

    /// The one-shots a snapshot field and a queued command both describe.
    private enum OneShot: CaseIterable {
        case paintClick, paintStroke, pour, craft, wandSlot, restart
    }

    /// What a one-shot can change.
    private struct Observation: Equatable {
        let digest: UInt64
        let wand: WandController?
        let flaskCells: Int?
        let generation: UInt64
    }

    private static let craftedSpellId = "golden_touch"

    private func snapshot(_ oneShot: OneShot, air: CellPosition, beside: CellPosition) -> InputSnapshot {
        switch oneShot {
        case .paintClick:
            return InputSnapshot(paintClicks: [InputSnapshot.PaintClick(cell: air, material: .solid)])
        case .paintStroke:
            return InputSnapshot(paintStrokes: [InputSnapshot.PaintStroke(from: air, to: air, radius: 2,
                                                                          material: .solid)])
        case .pour:
            return InputSnapshot(fluidActions: [.pour(at: beside)])
        case .craft:
            return InputSnapshot(craftingActions: [.tryCraft])
        case .wandSlot:
            return InputSnapshot(wandSlotDelta: 1)
        case .restart:
            return InputSnapshot(runControl: .restart(newSeed: false))
        }
    }

    private func enqueue(_ oneShot: OneShot, on worker: SimulationWorker,
                         air: CellPosition, beside: CellPosition) throws {
        let nextTick = worker.readFront().totalSteps + 1
        switch oneShot {
        case .paintClick:
            worker.enqueueCommand(.paint(at: air, material: .solid), targetTick: nextTick)
        case .paintStroke:
            worker.enqueueCommand(.paintStroke(from: air, to: air, radius: 2, material: .solid), targetTick: nextTick)
        case .pour:
            worker.enqueueCommand(.fluidAction(.pour(at: beside)), targetTick: nextTick)
        case .craft:
            let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById[Self.craftedSpellId])
            worker.enqueueCommand(.tryCraft(spell: Spell(blueprint: blueprint), request: 1), targetTick: 0)
        case .wandSlot:
            worker.enqueueCommand(.cycleWandSlot(1), targetTick: nextTick)
        case .restart:
            worker.enqueueRunStart(.restart(newSeed: false))
        }
    }

    /// The state three ticks after `oneShot` reached a new worker through its
    /// snapshot field, its command, both or neither. A Cave Run's flask starts
    /// with four water cells.
    private func observe(_ oneShot: OneShot, streamed: Bool, field: Bool, command: Bool) throws -> Observation {
        // No starting run cache: the caller compares runs of the same inputs.
        let worker = startedWorker(streamed: streamed, craftAnywhere: true, startingRunCache: nil)
        // The worker delivers a craft only while this callback is set.
        worker.onCraftSettled = { _, _ in }
        if var run = worker.caveRunForTesting {
            run.flask.contents = [.water: 4]
            worker.caveRunForTesting = run
        }
        let air = try XCTUnwrap(airCell(in: worker))
        // The flask reaches the column beside the body.
        // A streamed start may stand beside a wall: pour on an open side.
        let front = worker.readFront()
        let center = front.character.cameraCenter
        let beside = try XCTUnwrap([CaveRun.flaskReach, -CaveRun.flaskReach]
            .map { CellPosition(x: center.x + $0, y: center.y) }
            .first { try front.snapshot.material(at: $0) == .empty })

        if field { worker.writeInput(snapshot(oneShot, air: air, beside: beside)) }
        if command { try enqueue(oneShot, on: worker, air: air, beside: beside) }
        worker.pump(steps: 3)
        return Observation(digest: worker.readFront().snapshot.digest,
                           wand: worker.wandControllerForTesting,
                           flaskCells: worker.caveRunForTesting?.flask.totalCells,
                           generation: worker.runGenerationForTesting)
    }

    /// The command queue owns these actions: the snapshot field alone changes
    /// nothing, and beside its command it adds nothing.
    func testQueueAndSnapshotNeverApplyOneActionTwice() throws {
        for streamed in [false, true] {
            for oneShot in OneShot.allCases {
                let message = "\(oneShot), streamed: \(streamed)"
                let neither = try observe(oneShot, streamed: streamed, field: false, command: false)
                let fieldOnly = try observe(oneShot, streamed: streamed, field: true, command: false)
                let commandOnly = try observe(oneShot, streamed: streamed, field: false, command: true)
                let both = try observe(oneShot, streamed: streamed, field: true, command: true)

                XCTAssertEqual(fieldOnly, neither, message)
                XCTAssertEqual(both, commandOnly, message)
                if oneShot == .pour, streamed {
                    XCTAssertEqual(commandOnly, neither, "a streamed run ignores fluid commands")
                    continue
                }
                XCTAssertNotEqual(commandOnly, neither, message)

                switch oneShot {
                case .paintClick, .paintStroke:
                    XCTAssertNotEqual(commandOnly.digest, neither.digest, message)
                case .pour:
                    XCTAssertEqual(neither.flaskCells, 4, message)
                    XCTAssertEqual(commandOnly.flaskCells, 3, message)
                case .craft:
                    let before = try XCTUnwrap(neither.wand).wand.slots.compactMap { $0?.blueprint.id }
                    let after = try XCTUnwrap(commandOnly.wand).wand.slots.compactMap { $0?.blueprint.id }
                    XCTAssertFalse(before.contains(Self.craftedSpellId), message)
                    XCTAssertEqual(after.filter { $0 == Self.craftedSpellId }.count, 1, message)
                case .wandSlot:
                    let before = try XCTUnwrap(neither.wand).wand
                    XCTAssertGreaterThanOrEqual(before.capacity, 3, "a double step must differ from a single one")
                    XCTAssertEqual(try XCTUnwrap(commandOnly.wand).wand.activeSlotIndex,
                                   (before.activeSlotIndex + 1) % before.capacity, message)
                case .restart:
                    XCTAssertEqual(commandOnly.generation, neither.generation + 1, message)
                }
            }
        }
    }
}

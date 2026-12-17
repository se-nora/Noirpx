import XCTest
import GamePresentation
import InputAdapters
import SimulationCore
@testable import Noirpx

/// The worker's tick reads the `InputSnapshot` it consumed, on a worker whose
/// thread is never started, driven by `pump(steps:)`. Movement reaches the
/// core through `characterInput`, held paint and cast through
/// `HeldInput(snapshot:)`, and one-shot actions only through the
/// `SimulationCommand` queue.
final class SimulationWorkerInputTests: XCTestCase {

    private static let seed: UInt64 = 7

    /// A started run with one published tick and a viewport around the
    /// character (the cave run clips paint to the chunks around it).
    private func startedWorker(streamed: Bool) -> SimulationWorker {
        let worker = SimulationWorker()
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

    private func moved(_ horizontal: Int8, streamed: Bool) -> SnapshotBundle {
        let worker = startedWorker(streamed: streamed)
        worker.writeInput(raw(horizontal))
        worker.pump(steps: 12)
        return worker.readFront()
    }

    private func assertOutOfRangeHorizontalMovesAsUnitStep(streamed: Bool) {
        let idle = moved(0, streamed: streamed)
        for (outOfRange, unit) in [(Int8(5), Int8(1)), (Int8(-5), Int8(-1))] {
            let rawRun = moved(outOfRange, streamed: streamed)
            let unitRun = moved(unit, streamed: streamed)
            XCTAssertEqual(rawRun.character, unitRun.character, "horizontal \(outOfRange)")
            XCTAssertEqual(rawRun.snapshot.digest, unitRun.snapshot.digest, "horizontal \(outOfRange)")
            XCTAssertNotEqual(unitRun.character.position.x, idle.character.position.x,
                              "horizontal \(unit) moves the character")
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
            let worker = startedWorker(streamed: false)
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
}

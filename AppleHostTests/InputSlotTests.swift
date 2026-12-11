import XCTest
import GamePresentation
import SimulationCore
@testable import Noirpx

/// Input edges written by the main thread reach the worker exactly once,
/// even when more frames are written than ticks consume.
final class InputSlotTests: XCTestCase {

    private func tapPayload() -> InputPayload {
        var payload = InputPayload()
        payload.heldInput.setCastHeld(true)   // press…
        payload.heldInput.setCastHeld(false)  // …and release before the frame is written
        return payload
    }

    private let tapCell = CellPosition(x: 3, y: 4)

    private func explosionPaintTapPayload() -> InputPayload {
        var payload = InputPayload()
        payload.explosionBrushSelected = true
        payload.heldInput.setPaintHeld(true, cell: tapCell)
        payload.heldInput.setPaintHeld(false, cell: nil)
        return payload
    }

    /// The painted blasts of the next `ticks` ticks the worker would run.
    private func paintedBlasts(from slot: InputSlot, ticks: Int) -> [BrushAction] {
        var trail = PaintedBlastTrail()
        return (0..<ticks).compactMap { _ in
            let payload = slot.consumeTransient()
            return payload.heldInput.brushAction(explosionSelected: payload.explosionBrushSelected,
                                                 material: payload.selectedMaterial, trail: &trail)
        }
    }

    func testPaintTapOverSeveralFramesGivesOneBlast() {
        let slot = InputSlot()
        slot.write(explosionPaintTapPayload())
        var idle = InputPayload()
        idle.explosionBrushSelected = true
        slot.write(idle)  // two more frames without a press, written before the worker ticks
        slot.write(idle)
        XCTAssertEqual(paintedBlasts(from: slot, ticks: 5), [.blast(center: tapCell, radius: 1)])
    }

    func testClearPaintPressDropsAnUnconsumedTap() {
        let slot = InputSlot()
        slot.write(explosionPaintTapPayload())
        slot.clearPaintPress()
        XCTAssertEqual(paintedBlasts(from: slot, ticks: 3), [])
    }

    func testCastTapBetweenFramesReachesWorkerOnce() {
        let slot = InputSlot()
        slot.write(tapPayload())
        let tick1 = slot.consumeTransient()
        XCTAssertFalse(tick1.heldInput.castHeld)
        XCTAssertTrue(tick1.heldInput.shouldAttemptCast(isCasting: false), "a tap starts a cast")
        let tick2 = slot.consumeTransient()
        XCTAssertFalse(tick2.heldInput.shouldAttemptCast(isCasting: false), "a tap starts only one cast")
    }

    func testCastPressIsNotOverwrittenByALaterFrameBeforeATick() {
        let slot = InputSlot()
        slot.write(tapPayload())
        slot.write(InputPayload())  // next frame, no press, written before the worker ticks
        XCTAssertTrue(slot.consumeTransient().heldInput.castPressed)
        XCTAssertFalse(slot.consumeTransient().heldInput.castPressed)
    }

    func testJumpPressIsNotOverwrittenByALaterFrameBeforeATick() {
        let slot = InputSlot()
        var jump = InputPayload()
        jump.controls = GameplayInputResult(horizontal: 0, jump: true, heldJump: true)
        slot.write(jump)
        var next = InputPayload()
        next.controls = GameplayInputResult(horizontal: 1, jump: false, heldJump: false)
        slot.write(next)
        let tick1 = slot.consumeTransient()
        XCTAssertTrue(tick1.controls.jump, "the unconsumed jump edge survives the newer frame")
        XCTAssertEqual(tick1.controls.horizontal, 1, "held state comes from the newest frame")
        XCTAssertFalse(tick1.controls.heldJump)
        XCTAssertFalse(slot.consumeTransient().controls.jump, "the jump edge is consumed once")
    }

    func testHeldCastPersistsAcrossTicks() {
        let slot = InputSlot()
        var held = InputPayload()
        held.heldInput.setCastHeld(true)
        slot.write(held)
        XCTAssertTrue(slot.consumeTransient().heldInput.castHeld)
        let later = slot.consumeTransient()
        XCTAssertTrue(later.heldInput.castHeld, "held state is not a one-shot")
        XCTAssertFalse(later.heldInput.castPressed)
        XCTAssertFalse(later.heldInput.shouldStopCast(isCasting: true), "holding does not cancel")
    }
}

import WorldTestSupport
import XCTest
import GamePresentation
import SimulationCore

/// The cast press edge lets a press released before the next tick start a cast.
final class HeldInputCastPressTests: XCTestCase {

    func testTapStartsCastOnceAndDoesNotHold() {
        var input = HeldInput()
        input.setCastHeld(true)
        input.setCastHeld(false)
        XCTAssertFalse(input.castHeld)
        XCTAssertTrue(input.castPressed)
        XCTAssertTrue(input.shouldAttemptCast(isCasting: false))
        input.clearCastPress()
        XCTAssertFalse(input.shouldAttemptCast(isCasting: false))
    }

    func testPressIsAnEdgeNotRepeatedWhileHeld() {
        var input = HeldInput()
        input.setCastHeld(true)
        input.clearCastPress()
        input.setCastHeld(true)  // still held: no new press
        XCTAssertFalse(input.castPressed)
        XCTAssertTrue(input.shouldAttemptCast(isCasting: false), "holding still attempts casts")
    }

    func testPressDoesNotStartWhileCasting() {
        var input = HeldInput()
        input.setCastHeld(true)
        XCTAssertFalse(input.shouldAttemptCast(isCasting: true))
    }

    /// A tap through the worker's order (attempt, tick, stop check) fires
    /// exactly the first spell, then the release cancels the rest.
    func testTapFiresOneSpellThroughWandController() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        let wand = run.activeWand
        var controller = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: 9, wandIndex: 0)
        var input = HeldInput()
        input.setCastHeld(true)
        input.setCastHeld(false)

        var fired = 0
        for _ in 0..<120 {
            let isCasting = !controller.isIdle
            if input.shouldAttemptCast(isCasting: isCasting) { _ = controller.tryStartCast() }
            fired += controller.tick().count
            if input.shouldStopCast(isCasting: isCasting) { controller.cancelCast() }
            input.clearCastPress()
        }
        XCTAssertEqual(fired, 1, "a tap fires one spell")
    }
}

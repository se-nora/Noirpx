import XCTest
import GamePresentation

/// A blocked attack (frozen player) stops the host from starting a cast.
final class HeldInputAttackBlockTests: XCTestCase {

    func testAttackBlockedSuppressesHeldAndPressedCast() {
        var held = HeldInput()
        held.setCastHeld(true)
        XCTAssertTrue(held.castHeld)
        XCTAssertFalse(held.shouldAttemptCast(isCasting: false, attackBlocked: true), "a held cast is suppressed")

        var pressed = HeldInput()
        pressed.latchCastPress()
        XCTAssertTrue(pressed.castPressed)
        XCTAssertFalse(pressed.shouldAttemptCast(isCasting: false, attackBlocked: true), "a pressed cast is suppressed")

        pressed.clearCastPress()
        XCTAssertFalse(pressed.shouldAttemptCast(isCasting: false, attackBlocked: false),
                       "the press was dropped, not buffered")
        XCTAssertTrue(held.shouldAttemptCast(isCasting: false, attackBlocked: false),
                      "a held cast fires on the first unblocked tick")
    }

    func testUnblockedAttackStillAttempts() {
        var held = HeldInput()
        held.setCastHeld(true)
        XCTAssertTrue(held.shouldAttemptCast(isCasting: false, attackBlocked: false))
        XCTAssertFalse(held.shouldAttemptCast(isCasting: true, attackBlocked: false), "a running sequence still wins")

        var pressed = HeldInput()
        pressed.latchCastPress()
        XCTAssertTrue(pressed.shouldAttemptCast(isCasting: false, attackBlocked: false))

        XCTAssertFalse(HeldInput().shouldAttemptCast(isCasting: false, attackBlocked: false), "no cast input")
    }

    func testAttackBlockedDefaultsToFalse() {
        for castHeld in [false, true] {
            for castPressed in [false, true] {
                var input = HeldInput()
                if castPressed { input.latchCastPress() }
                if castHeld { input.setCastHeld(true) }
                for isCasting in [false, true] {
                    XCTAssertEqual(input.shouldAttemptCast(isCasting: isCasting),
                                   input.shouldAttemptCast(isCasting: isCasting, attackBlocked: false),
                                   "held \(castHeld) pressed \(castPressed) casting \(isCasting)")
                }
            }
        }
    }
}

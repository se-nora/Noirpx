import GamePresentation
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// The hat creates no array when it comes off, flies, lies there and returns.
final class DetachedPieceAllocationTests: XCTestCase {
    private static let position = CellPosition(x: 0, y: 0)
    private static let farPosition = CellPosition(x: 400, y: 0)
    /// Out of reach first, so the measured calls look through the events.
    private static let blasts = [blast(at: CellPosition(x: -40, y: 2)), blast(at: CellPosition(x: -3, y: 2))]

    private static func blast(at center: CellPosition) -> ExplosionDamageEvent {
        ExplosionDamageEvent(center: center, power: 10, radius: 4, tick: 1)
    }

    private static func floor(_ cell: CellPosition) -> DetachedPieceCell { cell.y < 0 ? .blocked : .open }

    /// Blows the hat off, then steps it `ticks` times. `while` rather than
    /// `for ... in`, which can allocate per iteration in Debug.
    private static func run(_ body: inout WitchBody, blasts: [ExplosionDamageEvent],
                            none: [ExplosionDamageEvent], ticks: Int) {
        body.advanceHat(at: position, blasts: blasts, sample: floor)
        var tick = 0
        while tick < ticks {
            body.advanceHat(at: farPosition, blasts: none, sample: floor)
            tick += 1
        }
    }

    func testFlightRestAndReturnAllocateNothing() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let blasts = Self.blasts
        var warmUp = WitchBody(at: Self.position)
        Self.run(&warmUp, blasts: blasts, none: [], ticks: 300)
        XCTAssertFalse(warmUp.isHatWorn)

        var body = WitchBody(at: Self.position)
        let flight = try meter.count { Self.run(&body, blasts: blasts, none: [], ticks: 300) }
        XCTAssertEqual(flight.callingThread, 0)
        XCTAssertEqual(body, warmUp)

        // Element by element: sharing the hat's array would make the step copy it.
        let lying = body.hat.positions.map { $0 }
        let rest = try meter.count { Self.run(&body, blasts: [], none: [], ticks: 60) }
        XCTAssertEqual(rest.callingThread, 0)
        XCTAssertEqual(body.hat.positions, lying)

        let again = try meter.count {
            body.returnHat()
            Self.run(&body, blasts: blasts, none: [], ticks: 60)
        }
        XCTAssertEqual(again.callingThread, 0)
        XCTAssertFalse(body.isHatWorn)
        XCTAssertEqual(body.hat.discontinuityCount, 3)
    }

    /// The renderer holds the last frames while the run steps on.
    func testHoldingAPublishedFrameDoesNotMakeTheNextStepAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var body = WitchBody(at: Self.position)
        Self.run(&body, blasts: Self.blasts, none: [], ticks: 5)
        XCTAssertFalse(body.isHatWorn)

        var tracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: Simulation(seed: 7).snapshot, previousSnapshot: nil,
            character: FixtureCharacter(position: Self.position), witch: body,
            creatures: [], blastFlash: nil, projectileSnapshots: [], debrisSnapshots: [], rigidBodySnapshots: [],
            animationTracking: &tracking)
        // Element by element: sharing the hat's array would make the step copy it.
        let before = body.hat.positions.map { $0 }
        let held = try withExtendedLifetime(frame) {
            try meter.count { Self.run(&body, blasts: [], none: [], ticks: 5) }
        }
        XCTAssertEqual(held.callingThread, 0)
        XCTAssertNotEqual(body.hat.positions, before)
    }
}

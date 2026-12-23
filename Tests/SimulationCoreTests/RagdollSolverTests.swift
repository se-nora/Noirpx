import XCTest
@testable import SimulationCore

/// Rods keep their length and bend limits hold without contact.
final class RagdollSolverTests: XCTestCase {

    private let openSpace: (CellPosition) -> Bool = { _ in false }

    /// The largest difference between a rod's length and its rest length, in Q8.
    private func largestRodError(_ body: RagdollBody) -> Double {
        body.rig.rods.map { rod in
            abs(RagdollGeometry.distance(body.positions[rod.from], body.positions[rod.to]) - Double(rod.restLength))
        }.max() ?? 0
    }

    func testOneDrivenEndRodSettles() throws {
        let fixture = try RagdollFixture.wand()
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        try body.drive(joint: 0, to: fixture.pose[0])
        var largest = 0.0
        for tick in 1...1200 {
            body.step(isBlocked: openSpace)
            if tick >= 600 { largest = max(largest, largestRodError(body)) }
        }
        XCTAssertLessThanOrEqual(largest, 2)
        // The wand started level and now hangs from its grip.
        XCTAssertEqual(body.positions[0], fixture.pose[0])
        XCTAssertLessThan(body.positions[1].y, -1000)
    }

    func testHangingRigRodError() throws {
        let fixture = try RagdollFixture.hanging()
        for facing in [RagdollFacing.right, .left] {
            var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: facing)
            try body.drive(joint: 0, to: fixture.pose[0])
            var largest = 0.0
            for tick in 1...2000 {
                body.step(isBlocked: openSpace)
                if tick >= 600 { largest = max(largest, largestRodError(body)) }
            }
            XCTAssertLessThanOrEqual(largest, 16, "\(facing)")
            XCTAssertEqual(body.positions[0], fixture.pose[0])
        }
    }

    /// The most any knee or elbow is on the wrong side, in Q8, over a shaken run.
    private func largestBendViolation(limited: Bool, facing: RagdollFacing) throws -> Double {
        let fixture = try RagdollFixture.hanging(bendLimits: limited ? RagdollFixture.hangingBendLimits : [])
        let limits = try RagdollFixture.hangingBendLimits.map { limit in
            (upper: try fixture.index(limit.upper), middle: try fixture.index(limit.middle),
             lower: try fixture.index(limit.lower), sign: limit.direction == .forward ? 1.0 : -1.0)
        }
        // Mirrored for left, so that the start pose satisfies the limits.
        let mirror: Int32 = facing == .right ? 1 : -1
        let pose = fixture.pose.map { FixedPoint(x: $0.x * mirror, y: $0.y) }
        var body = try RagdollBody(rig: fixture.rig, pose: pose, facing: facing)
        var largest = -Double.infinity
        for tick in 0..<720 {
            // From -3 to 3 cells and back in 12 ticks.
            let phase = tick % 12
            let shake = Int32(phase < 6 ? phase : 12 - phase) * 256 - 768
            try body.drive(joint: 0, to: pose[0] + FixedPoint(x: shake, y: 0))
            body.step(isBlocked: openSpace)
            for limit in limits {
                let side = RagdollGeometry.side(upper: body.positions[limit.upper], middle: body.positions[limit.middle],
                                                lower: body.positions[limit.lower])
                largest = max(largest, -side * limit.sign * Double(mirror))
            }
        }
        return largest
    }

    func testBendLimitsHoldWhenShaken() throws {
        for facing in [RagdollFacing.right, .left] {
            XCTAssertLessThanOrEqual(try largestBendViolation(limited: true, facing: facing), 16, "\(facing)")
            XCTAssertGreaterThan(try largestBendViolation(limited: false, facing: facing), 16,
                                 "\(facing): without limits the shaking bends joints the wrong way")
        }
    }

    /// Turning around swings knees and elbows to the other side.
    func testFacingFlipsBendLimits() throws {
        let fixture = try RagdollFixture.hanging()
        let knee = try fixture.index("nearKnee")
        let hip = try fixture.index("hip")
        let foot = try fixture.index("nearFoot")
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        try body.drive(joint: 0, to: fixture.pose[0])
        func kneeSide() -> Double {
            RagdollGeometry.side(upper: body.positions[hip], middle: body.positions[knee], lower: body.positions[foot])
        }
        body.step(isBlocked: openSpace)
        XCTAssertGreaterThan(kneeSide(), 16)
        body.facing = .left
        body.step(isBlocked: openSpace)
        XCTAssertLessThanOrEqual(kneeSide(), 16)
    }
}

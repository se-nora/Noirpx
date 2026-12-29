import XCTest
@testable import SimulationCore

/// Placing, driving and releasing a ragdoll, and the errors of those calls.
final class RagdollDriveTests: XCTestCase {

    private let openSpace: (CellPosition) -> Bool = { _ in false }

    func testDrivenJointsEqualTargets() throws {
        let fixture = try RagdollFixture.hanging()
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        let driven = try [fixture.index("crown"), fixture.index("nearHand"), fixture.index("farFoot")]
        var random = RagdollTestRandom(seed: 1)
        // Joints sit in walls half of the time: driven ones ignore cells.
        let isBlocked: (CellPosition) -> Bool = { ($0.x + $0.y) & 1 == 0 }
        for tick in 0..<200 {
            var targets: [FixedPoint] = []
            for joint in driven {
                let target = fixture.pose[joint] + FixedPoint(
                    x: Int32(random.next(in: -1200...1200)), y: Int32(random.next(in: -1200...1200)))
                try body.drive(joint: joint, to: target)
                XCTAssertEqual(body.positions[joint], target, "before the step of tick \(tick)")
                targets.append(target)
            }
            // The last target holds through a second step without a drive.
            for _ in 0..<2 {
                body.step(isBlocked: isBlocked)
                XCTAssertEqual(driven.map { body.positions[$0] }, targets, "tick \(tick)")
            }
        }
    }

    func testReleaseKeepsMotion() throws {
        let fixture = try RagdollFixture.single()
        for step in [FixedPoint(x: 512, y: 0), FixedPoint(x: -512, y: 0), FixedPoint(x: 0, y: 512),
                     FixedPoint(x: 300, y: -412)] {
            var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
            var expected = fixture.pose[0]
            for _ in 0..<5 {
                try body.drive(joint: 0, to: expected)
                body.step(isBlocked: openSpace)
                expected += step
            }
            expected -= step
            try body.release(from: RagdollGeometry.cell(fixture.pose[0]), impulse: .zero, isBlocked: openSpace)
            XCTAssertEqual(body.positions[0], expected, "open space leaves the joint in place")
            for tick in 1...20 {
                body.step(isBlocked: openSpace)
                expected += step
                XCTAssertEqual(body.positions[0], expected, "tick \(tick) of \(step)")
            }
        }
    }

    /// A joint that was held still on its last tick has no motion to keep.
    func testReleaseAfterHoldingStillHasNoMotion() throws {
        let fixture = try RagdollFixture.single()
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        try body.drive(joint: 0, to: fixture.pose[0])
        body.step(isBlocked: openSpace)
        let target = fixture.pose[0] + FixedPoint(x: 700, y: 0)
        try body.drive(joint: 0, to: target)
        body.step(isBlocked: openSpace)
        body.step(isBlocked: openSpace)
        try body.release(from: CellPosition(x: 0, y: 0), impulse: .zero, isBlocked: openSpace)
        for _ in 0..<5 { body.step(isBlocked: openSpace) }
        XCTAssertEqual(body.positions[0], target)
    }

    func testImpulseDirection() throws {
        let fixture = try RagdollFixture.hat(tuning: RagdollFixture.driftTuning)
        for impulse in [FixedPoint(x: 400, y: 0), FixedPoint(x: -400, y: 0),
                        FixedPoint(x: 0, y: 400), FixedPoint(x: 0, y: -400)] {
            var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
            try body.launch(from: fixture.pose, impulse: impulse, isBlocked: openSpace)
            XCTAssertEqual(body.positions, fixture.pose)
            for _ in 0..<10 { body.step(isBlocked: openSpace) }
            let travelled = FixedPoint(x: impulse.x * 10, y: impulse.y * 10)
            XCTAssertEqual(body.positions, fixture.pose.map { $0 + travelled }, "impulse \(impulse)")
        }
    }

    func testTipIsProportionalToHeightAndMirrors() throws {
        // Without rods, so that each joint keeps exactly its own part.
        let heights: [Int32] = [0, 256, 768, 1024]
        let rig = try RagdollRig(
            joints: heights.enumerated().map {
                .init(name: "joint\($0.offset)", referencePosition: FixedPoint(x: 128, y: 128 + $0.element),
                      inverseMass: 1, groundRadius: 0)
            }, rods: [], bendLimits: [], tuning: RagdollFixture.driftTuning)
        let pose = heights.map { FixedPoint(x: 128, y: 128 + $0) }
        for tip in [Int32(16), -16, 0] {
            var body = try RagdollBody(rig: rig, pose: pose, facing: .right)
            for joint in pose.indices { try body.drive(joint: joint, to: pose[joint]) }
            body.step(isBlocked: openSpace)
            try body.release(from: CellPosition(x: 0, y: 0), impulse: FixedPoint(x: 8, y: 0), tipPerCell: tip,
                             isBlocked: openSpace)
            XCTAssertEqual(body.positions, pose, "the release itself moves nothing")
            body.step(isBlocked: openSpace)
            XCTAssertEqual(body.positions, zip(pose, heights).map { $0 + FixedPoint(x: 8 + tip * $1 / 256, y: 0) })
        }
    }

    func testReleaseSpeedIsHeldToTheCap() throws {
        let fixture = try RagdollFixture.single()
        for impulse in [FixedPoint(x: .max, y: .max), FixedPoint(x: .min, y: .min), FixedPoint(x: 9000, y: -100)] {
            var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
            try body.launch(from: fixture.pose, impulse: impulse, isBlocked: openSpace)
            body.step(isBlocked: openSpace)
            let moved = RagdollGeometry.distance(fixture.pose[0], body.positions[0])
            XCTAssertLessThanOrEqual(moved, 4096)
            XCTAssertGreaterThan(moved, 4080)
            XCTAssertEqual((body.positions[0].x - fixture.pose[0].x).signum(), impulse.x.signum())
            XCTAssertEqual((body.positions[0].y - fixture.pose[0].y).signum(), impulse.y.signum())
        }
    }

    /// Only the driven joint takes the impulse; a free joint that was falling
    /// keeps falling as if there had been no release.
    func testPartialReleaseLeavesUndrivenJointsAlone() throws {
        let tuning = RagdollTuning(damping: 0, friction: 0)
        let rig = try RagdollRig(
            joints: [.init(name: "held", referencePosition: FixedPoint(x: 128, y: 128),
                           inverseMass: 1, groundRadius: 0),
                     .init(name: "loose", referencePosition: FixedPoint(x: -1408, y: 128),
                           inverseMass: 1, groundRadius: 0)],
            rods: [], bendLimits: [], tuning: tuning)
        let start = [FixedPoint(x: 128, y: 128), FixedPoint(x: -1408, y: 128)]
        var body = try RagdollBody(rig: rig, pose: start, facing: .right)
        for _ in 0..<10 {
            try body.drive(joint: 0, to: start[0])
            body.step(isBlocked: openSpace)
        }
        XCTAssertLessThan(body.positions[1].y, start[1].y - 1024, "the free joint is moving")

        var control = body
        let before = body.positions
        try body.release(from: CellPosition(x: 0, y: 0), impulse: FixedPoint(x: 600, y: 900),
                         isBlocked: openSpace)
        XCTAssertEqual(body.positions, before)
        for tick in 1...30 {
            body.step(isBlocked: openSpace)
            control.step(isBlocked: openSpace)
            XCTAssertEqual(body.positions[1], control.positions[1], "tick \(tick)")
            XCTAssertEqual(control.positions[0], start[0])
            XCTAssertEqual(body.positions[0].x, start[0].x + Int32(600 * tick), "tick \(tick)")
        }
    }

    /// With rods, releasing the one driven joint writes no other joint.
    func testPartialReleaseMovesNoUndrivenJoint() throws {
        let fixture = try RagdollFixture.hat()
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        for tick in 0..<8 {
            try body.drive(joint: 3, to: fixture.pose[3] + FixedPoint(x: Int32(tick) * 90, y: 0))
            body.step(isBlocked: openSpace)
        }
        let before = body.positions
        try body.release(from: RagdollGeometry.cell(before[3]), impulse: FixedPoint(x: 700, y: 700),
                         isBlocked: openSpace)
        XCTAssertEqual(body.positions, before)
    }

    /// Driving a flying, buried or resting body starts it afresh: from then on it
    /// moves like a new body in the same pose.
    func testDriveAgainClearsState() throws {
        let fixture = try RagdollFixture.hat(tuning: .init(gravity: 0))
        let floor: (CellPosition) -> Bool = { $0.y < -20 }

        var flying = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        try flying.launch(from: fixture.pose, impulse: FixedPoint(x: 900, y: 300), isBlocked: floor)
        for _ in 0..<3 { flying.step(isBlocked: floor) }
        XCTAssertNotEqual(flying.positions, fixture.pose)

        var buried = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        buried.step(isBlocked: { _ in true })
        XCTAssertTrue(buried.isBuried)

        var resting = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        for _ in 0..<40 { resting.step(isBlocked: floor) }
        XCTAssertTrue(resting.isResting)

        for (name, used) in [("flying", flying), ("buried", buried), ("resting", resting)] {
            var body = used
            var fresh = try RagdollBody(rig: fixture.rig, pose: body.positions, facing: .right)
            let start = body.positions
            try body.drive(joint: 0, to: start[0])
            try fresh.drive(joint: 0, to: start[0])
            XCTAssertFalse(body.isResting, name)
            XCTAssertFalse(body.isBuried, name)
            body.step(isBlocked: floor)
            fresh.step(isBlocked: floor)
            XCTAssertEqual(body, fresh, name)
            // Without gravity only leftover velocity could move the free joints.
            for index in start.indices {
                XCTAssertLessThanOrEqual(RagdollGeometry.distance(start[index], body.positions[index]), 4, name)
            }
            try body.release(from: RagdollGeometry.cell(start[0]), impulse: .zero, isBlocked: floor)
            try fresh.release(from: RagdollGeometry.cell(start[0]), impulse: .zero, isBlocked: floor)
            for _ in 0..<60 {
                body.step(isBlocked: floor)
                fresh.step(isBlocked: floor)
            }
            XCTAssertEqual(body, fresh, name)
        }
    }

    func testPlaceTeleportsWithoutVelocity() throws {
        let fixture = try RagdollFixture.hat(tuning: RagdollFixture.driftTuning)
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        try body.launch(from: fixture.pose, impulse: FixedPoint(x: 900, y: 300), isBlocked: openSpace)
        body.step(isBlocked: openSpace)
        let target = fixture.pose(cellX: -300, cellY: 40)
        try body.place(target, facing: .left)
        XCTAssertEqual(body, try RagdollBody(rig: fixture.rig, pose: target, facing: .left))
        for _ in 0..<5 { body.step(isBlocked: openSpace) }
        XCTAssertEqual(body.positions, target)
    }

    func testInvalidCallsThrowAndChangeNothing() throws {
        let fixture = try RagdollFixture.wand()
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        try body.launch(from: fixture.pose, impulse: FixedPoint(x: 300, y: 200), isBlocked: openSpace)
        body.step(isBlocked: openSpace)
        let limit = SimulationGrid.coordinateLimit
        let outside = FixedPoint(x: Int32(limit + 1) * 256, y: 0)
        let below = FixedPoint(x: 0, y: Int32(-limit) * 256 - 1)
        let origin = CellPosition(x: 0, y: 0)

        func assertRefused(_ expected: RagdollBodyError, _ body: inout RagdollBody, line: UInt = #line,
                           _ call: (inout RagdollBody) throws -> Void) {
            let before = body
            XCTAssertThrowsError(try call(&body), "\(expected)", line: line) {
                XCTAssertEqual($0 as? RagdollBodyError, expected, line: line)
            }
            XCTAssertEqual(body, before, "\(expected)", line: line)
        }

        assertRefused(.unknownJoint(2), &body) { try $0.drive(joint: 2, to: .zero) }
        assertRefused(.unknownJoint(-1), &body) { try $0.drive(joint: -1, to: .zero) }
        assertRefused(.positionOutOfBounds(joint: 1), &body) { try $0.drive(joint: 1, to: outside) }
        assertRefused(.positionOutOfBounds(joint: 0), &body) { try $0.drive(joint: 0, to: below) }
        assertRefused(.poseJointCountMismatch(expected: 2, actual: 1), &body) {
            try $0.place([.zero], facing: .left)
        }
        assertRefused(.poseJointCountMismatch(expected: 2, actual: 3), &body) {
            try $0.place([.zero, .zero, outside], facing: .left)
        }
        assertRefused(.positionOutOfBounds(joint: 1), &body) { try $0.place([.zero, outside], facing: .left) }
        assertRefused(.noDrivenJoint, &body) {
            try $0.release(from: CellPosition(x: limit + 1, y: 0), impulse: .zero, isBlocked: { _ in true })
        }

        try body.drive(joint: 0, to: FixedPoint(x: 128, y: 128))
        for cell in [CellPosition(x: limit + 1, y: 0), CellPosition(x: 0, y: -limit - 1),
                     CellPosition(x: .max, y: .min)] {
            assertRefused(.anchorOutOfBounds(cell), &body) {
                try $0.release(from: cell, impulse: .zero, isBlocked: { cell in
                    XCTFail("asked about \(cell)")
                    return false
                })
            }
        }
        assertRefused(.anchorBlocked(origin), &body) {
            try $0.release(from: origin, impulse: .zero, isBlocked: { $0 == origin })
        }

        for (pose, expected) in [
            ([FixedPoint.zero], RagdollBodyError.poseJointCountMismatch(expected: 2, actual: 1)),
            ([.zero, below], .positionOutOfBounds(joint: 1)),
        ] {
            XCTAssertThrowsError(try RagdollBody(rig: fixture.rig, pose: pose, facing: .right)) {
                XCTAssertEqual($0 as? RagdollBodyError, expected)
            }
        }
    }
}

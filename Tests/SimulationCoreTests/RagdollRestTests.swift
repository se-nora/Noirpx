import XCTest
@testable import SimulationCore

/// A body on static ground comes to a complete stop and wakes when its support
/// goes.
final class RagdollRestTests: XCTestCase {

    func testRestAndWake() throws {
        let floor: (CellPosition) -> Bool = { $0.y < 0 }
        let scenes: [(name: String, fixture: RagdollFixture, impulse: FixedPoint)] = [
            ("wand dropped", try .wand(), .zero), ("wand thrown", try .wand(), FixedPoint(x: 700, y: 500)),
            ("hat dropped", try .hat(), .zero), ("hat thrown", try .hat(), FixedPoint(x: -700, y: 500)),
        ]
        for (name, fixture, impulse) in scenes {
            let start = fixture.pose(cellX: 0, cellY: 6)
            var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
            try body.launch(from: start, impulse: impulse, isBlocked: floor)
            for _ in 0..<600 { body.step(isBlocked: floor) }
            XCTAssertTrue(body.isResting, name)
            XCTAssertFalse(body.isBuried, name)
            let rest = body.positions
            XCTAssertLessThan(try XCTUnwrap(rest.map(\.y).min()), 2 * 256, "\(name) landed")
            for tick in 1...60 {
                body.step(isBlocked: floor)
                XCTAssertTrue(body.isResting, "\(name), tick \(tick)")
                XCTAssertEqual(body.positions, rest, "\(name), tick \(tick)")
            }
            body.step(isBlocked: { _ in false })
            XCTAssertFalse(body.isResting, name)
            for _ in 0..<30 { body.step(isBlocked: { _ in false }) }
            for index in rest.indices {
                XCTAssertLessThan(body.positions[index].y, rest[index].y - 1024, "\(name), joint \(index)")
            }
        }
    }

    func testThrownBodiesRestOnRoughGround() throws {
        let rough = RagdollRoughThrow.isBlocked
        for (name, fixture) in [("hat", try RagdollFixture.hat()), ("figure", try RagdollFixture.hanging())] {
            for roughThrow in RagdollRoughThrow.all {
                let scene = "\(name), round \(roughThrow.round)"
                let start = roughThrow.start(fixture)
                var body = try RagdollBody(rig: fixture.rig, pose: start, facing: roughThrow.facing)
                try body.launch(from: start, impulse: roughThrow.impulse, isBlocked: rough)
                var restTick: Int?
                for tick in 1...600 where restTick == nil {
                    body.step(isBlocked: rough)
                    if body.isResting { restTick = tick }
                }
                guard restTick != nil else {
                    XCTFail("\(scene): still awake after 600 ticks")
                    continue
                }
                let rest = body.positions
                for tick in 1...60 {
                    body.step(isBlocked: rough)
                    XCTAssertTrue(body.isResting, "\(scene), tick \(tick)")
                    XCTAssertEqual(body.positions, rest, "\(scene), tick \(tick)")
                }
                for _ in 0..<30 { body.step(isBlocked: { _ in false }) }
                XCTAssertFalse(body.isResting, scene)
                for index in rest.indices {
                    XCTAssertLessThan(body.positions[index].y, rest[index].y - 1024, "\(scene), joint \(index)")
                }
            }
        }
    }

    /// Ground holds a joint up but does not lift it: a joint that comes in over a
    /// column edge below its ground radius keeps its height. A lift there kicks
    /// the body at every crossing and can keep it awake for good.
    func testColumnEdgeDoesNotLiftJoint() throws {
        let fixture = try RagdollFixture.single(groundRadius: 64)
        let ledge: (CellPosition) -> Bool = { $0.x >= 1 && $0.y < 0 }
        let start = [FixedPoint(x: 128, y: 20)]
        var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
        try body.launch(from: start, impulse: FixedPoint(x: 40, y: 0), isBlocked: ledge)
        for tick in 1...10 {
            body.step(isBlocked: ledge)
            XCTAssertEqual(body.positions[0], FixedPoint(x: 128 + Int32(tick) * 40, y: 20), "tick \(tick)")
        }
    }

    /// Turning a resting body around puts its knees on the wrong side, which
    /// ends the rest. Without gravity the figure rests in the air, bent as in its
    /// reference pose.
    func testFacingFlipWakesRestingBody() throws {
        let fixture = try RagdollFixture.hanging(tuning: .init(gravity: 0))
        let openSpace: (CellPosition) -> Bool = { _ in false }
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        for _ in 0..<60 { body.step(isBlocked: openSpace) }
        XCTAssertTrue(body.isResting)
        let hip = try fixture.index("hip")
        let knee = try fixture.index("nearKnee")
        let foot = try fixture.index("nearFoot")
        func kneeSide() -> Double {
            RagdollGeometry.side(upper: body.positions[hip], middle: body.positions[knee], lower: body.positions[foot])
        }
        XCTAssertGreaterThan(kneeSide(), 16)
        let rest = body.positions

        body.facing = .left
        XCTAssertEqual(body.positions, rest)
        body.step(isBlocked: openSpace)
        XCTAssertFalse(body.isResting)
        XCTAssertNotEqual(body.positions, rest)
        XCTAssertLessThanOrEqual(kneeSide(), 16)
    }

    /// A driven joint may move at any time, so its body never rests.
    func testDrivenBodyDoesNotRest() throws {
        let fixture = try RagdollFixture.hat()
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        try body.drive(joint: 0, to: fixture.pose[0])
        for _ in 0..<200 {
            body.step(isBlocked: { $0.y < -20 })
            XCTAssertFalse(body.isResting)
        }
    }
}

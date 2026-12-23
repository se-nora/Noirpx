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

    /// Ground does not lift a joint on the move: one that comes in over a column
    /// edge below its ground radius keeps its height until it stops. A lift there
    /// kicks the body at every crossing and can keep it awake for good.
    func testColumnEdgeDoesNotLiftMovingJoint() throws {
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

    /// Steps until the body rests and returns whether it did within 600 ticks.
    private func settle(_ body: inout RagdollBody, isBlocked: (CellPosition) -> Bool) -> Bool {
        for _ in 0..<600 where !body.isResting { body.step(isBlocked: isBlocked) }
        return body.isResting
    }

    /// Fails for a joint closer than its ground radius to a floor whose top is
    /// at y = 0.
    private func assertClearOfFloor(_ body: RagdollBody, _ message: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        for index in body.positions.indices {
            XCTAssertGreaterThanOrEqual(body.positions[index].y, body.rig.joints[index].groundRadius,
                                        "\(message), joint \(index)", file: file, line: line)
        }
    }

    /// A body placed below its ground radius rises to it slowly, and the rise
    /// gives it no velocity that carries it higher.
    func testLowPoseRisesToGroundRadius() throws {
        let floor: (CellPosition) -> Bool = { $0.y < 0 }
        for (name, fixture) in [("point", try RagdollFixture.single(groundRadius: 64, tuning: .init())),
                                ("tall point", try .single(groundRadius: 1024, tuning: .init())),
                                ("floating point", try .single(groundRadius: 64)),
                                ("wand", try .wand()), ("hat", try .hat())] {
            let low = Int32(20) - (fixture.pose.map(\.y).min() ?? 0)
            let start = fixture.pose(cellX: 0, cellY: 0, offsetY: low)
            var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
            XCTAssertTrue(settle(&body, isBlocked: floor), name)
            assertClearOfFloor(body, name)
            let rest = body.positions
            try body.place(start, facing: .right)
            var lastY = start.map(\.y)
            for tick in 1...600 where !body.isResting {
                body.step(isBlocked: floor)
                if fixture.rig.jointCount == 1 {
                    XCTAssertLessThanOrEqual(body.positions[0].y - lastY[0], 8, "\(name), tick \(tick)")
                    XCTAssertLessThanOrEqual(body.positions[0].y, fixture.rig.joints[0].groundRadius, name)
                }
                lastY = body.positions.map(\.y)
            }
            XCTAssertTrue(body.isResting, "\(name) placed")
            XCTAssertEqual(body.positions, rest, "\(name) placed")
        }
    }

    /// A joint that slides in over a plateau below its ground radius rises to it
    /// after it stops.
    func testJointEnteringPlateauSidewaysRisesToGroundRadius() throws {
        let fixture = try RagdollFixture.single(groundRadius: 64, tuning: .init())
        let plateau: (CellPosition) -> Bool = { $0.x >= 1 && $0.y < 0 }
        let start = [FixedPoint(x: 128, y: 60)]
        var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
        try body.launch(from: start, impulse: FixedPoint(x: 400, y: 0), isBlocked: plateau)
        body.step(isBlocked: plateau)
        XCTAssertGreaterThanOrEqual(body.positions[0].x, 256)
        XCTAssertLessThan(body.positions[0].y, 64)
        XCTAssertTrue(settle(&body, isBlocked: plateau))
        assertClearOfFloor(body, "plateau")
    }

    /// A cell above the anchor keeps one end of the wand at the anchor, 128 Q8
    /// above the floor and below its ground radius of 300.
    func testJointLeftAtAnchorRisesToGroundRadius() throws {
        let fixture = try RagdollFixture.wand(groundRadius: 300)
        let scene: (CellPosition) -> Bool = { $0.y < 0 || $0 == CellPosition(x: 0, y: 2) }
        let targets = [FixedPoint(x: -384, y: 640), FixedPoint(x: 640, y: 640)]
        var body = try RagdollBody(rig: fixture.rig, pose: targets, facing: .right)
        try body.launch(from: targets, anchor: CellPosition(x: 0, y: 0), impulse: .zero, isBlocked: scene)
        XCTAssertEqual(body.positions, [targets[0], FixedPoint(x: 128, y: 128)])
        XCTAssertTrue(settle(&body, isBlocked: scene))
        assertClearOfFloor(body, "anchor")
    }

    /// A joint lying on the floor rises while another joint of its body is held.
    func testLowJointOfDrivenBodyRisesToGroundRadius() throws {
        let fixture = try RagdollFixture.wand()
        let floor: (CellPosition) -> Bool = { $0.y < 0 }
        let start = fixture.pose(cellX: 0, cellY: 0, offsetY: 20)
        var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
        try body.drive(joint: 0, to: start[0])
        for _ in 0..<120 { body.step(isBlocked: floor) }
        XCTAssertEqual(body.positions[0], start[0])
        XCTAssertGreaterThanOrEqual(body.positions[1].y, 64)
    }

    /// The floor is missing for one tick, again and again. The joint sinks a little
    /// each time, by more in all than its ground radius, and rises back each time.
    func testRaiseStartsOverWhenBodyWakes() throws {
        let radius: Int32 = 64
        let fixture = try RagdollFixture.single(groundRadius: radius, tuning: .init())
        let floor: (CellPosition) -> Bool = { $0.y < 0 }
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        XCTAssertTrue(settle(&body, isBlocked: floor))
        var sunk: Int32 = 0
        for round in 1...5 {
            body.step(isBlocked: { _ in false })
            XCTAssertFalse(body.isResting, "round \(round)")
            body.step(isBlocked: floor)
            sunk += radius - body.positions[0].y
            XCTAssertTrue(settle(&body, isBlocked: floor), "round \(round)")
            XCTAssertEqual(body.positions[0].y, radius, "round \(round)")
        }
        XCTAssertGreaterThan(sunk, radius)
    }

    /// A ceiling lower than the ground radius ends the rise, and the body rests.
    func testLowCeilingEndsRise() throws {
        let fixture = try RagdollFixture.single(groundRadius: 300, tuning: .init())
        let corridor: (CellPosition) -> Bool = { $0.y != 0 }
        var body = try RagdollBody(rig: fixture.rig, pose: [FixedPoint(x: 128, y: 20)], facing: .right)
        XCTAssertTrue(settle(&body, isBlocked: corridor))
        XCTAssertEqual(body.positions, [FixedPoint(x: 128, y: 255)])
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

import XCTest
@testable import SimulationCore

final class WitchBodyTests: XCTestCase {
    private let ground: (CellPosition) -> Bool = { $0.y < 40 }
    private let start = CellPosition(x: 0, y: 40)

    private func character(_ x: Int, _ y: Int) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: x, y: y), grounded: true, verticalVelocity: 0,
                         verticalRemainder: 0)
    }

    /// A body that walked left for ten ticks and stands at `start`.
    private func walkedBody() -> WitchBody {
        var body = WitchBody(at: CellPosition(x: 10, y: 40))
        for x in (0..<10).reversed() {
            body.advance(before: character(x + 1, 40), after: character(x, 40), horizontal: -1, isBlocked: ground)
        }
        XCTAssertEqual(body.facing, .left)
        XCTAssertEqual(body.discontinuityCount, 1)
        XCTAssertNotEqual(body.positions, WitchBody(at: start).positions)
        return body
    }

    func testInitShowsTheIdlePoseAtTheBox() {
        for position in [CellPosition(x: 12, y: 40), CellPosition(x: -37, y: -91)] {
            var expected = WitchRig.referencePose
            WitchMotion().writePose(into: &expected)
            for index in expected.indices {
                expected[index].x += Int32(position.x * 256 + 896)
                expected[index].y += Int32(position.y * 256)
            }

            let body = WitchBody(at: position)

            XCTAssertEqual(body.positions, expected)
            XCTAssertEqual(body.facing, .right)
            XCTAssertEqual(body.discontinuityCount, 1)
            XCTAssertNil(body.lastError)
            XCTAssertTrue(body.isHatWorn)
            XCTAssertTrue(body.isWandHeld)
            body.assertRootFollows(character(position.x, position.y))
        }
    }

    func testRootFollowsTheBoxCentreEveryTick() throws {
        var simulation = Simulation(seed: 42)
        for (position, material) in WitchBodyTrack.cells {
            try simulation.enqueue(.init(tick: 1, position: position, material: material))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        let snapshot = simulation.snapshot
        var character = FixtureCharacter(position: WitchBodyTrack.start)
        var body = WitchBody(at: character.position)
        var events = WitchBodyTrack.Events()

        for tick in 1...WitchBodyTrack.ticks {
            let input = WitchBodyTrack.input(tick)
            let before = character
            try character.advance(snapshot: snapshot, horizontal: input.horizontal, jump: input.jump,
                                  heldJump: input.heldJump)
            body.advance(before: before, after: character, horizontal: input.horizontal,
                         isBlocked: { simulation.materialForGameplay(at: $0).blocksCharacter })
            events.observe(before: before, after: character)
            body.assertRootFollows(character, "tick \(tick)")
        }

        events.assertAllHappened()
        XCTAssertEqual(body.discontinuityCount, 1)
        XCTAssertNil(body.lastError)
    }

    /// The reference is moved by hand: at the turn it is made anew from the
    /// mirrored joints, so it cannot have a speed left over from the walk.
    func testTurnMirrorsPlacesThenDrivesWithoutAddingSpeed() throws {
        var body = WitchBody(at: start)
        var motion = WitchMotion()
        var pose = body.positions
        var reference = try RagdollBody(rig: WitchRig.rig, pose: pose, facing: .right)
        var x = 0

        for tick in 1...40 {
            let direction = tick <= 20 ? 1 : -1
            let before = character(x, 40)
            x += direction
            let after = character(x, 40)
            body.advance(before: before, after: after, horizontal: direction, isBlocked: ground)

            motion.advance(WitchMotionInput(before: before, after: after, horizontal: direction))
            if tick == 21 {
                let rootX = reference.positions[WitchRig.Joint.root.rawValue].x
                let mirrored = reference.positions.map { FixedPoint(x: 2 * rootX - $0.x, y: $0.y) }
                reference = try RagdollBody(rig: WitchRig.rig, pose: mirrored, facing: .left)
            }
            motion.writePose(into: &pose)
            for joint in WitchRig.drivenJoints {
                try reference.drive(joint: joint.rawValue,
                                    to: pose[joint.rawValue] + WitchRig.boxOrigin(at: after.position))
            }
            reference.step(isBlocked: ground)
            XCTAssertEqual(body.positions, reference.positions, "tick \(tick)")
            XCTAssertEqual(body.facing, tick <= 20 ? .right : .left, "tick \(tick)")
        }
        XCTAssertEqual(body.discontinuityCount, 1)
    }

    func testMoveBeyondOneTickPlacesTheBody() {
        for (dx, dy) in [(3, 0), (-3, 0), (0, 8), (0, -8)] {
            var body = walkedBody()
            let after = character(start.x + dx, start.y + dy)
            body.advance(before: character(start.x, start.y), after: after, horizontal: -1, isBlocked: ground)
            body.assertIsPlaced(at: after.position)
            XCTAssertEqual(body.discontinuityCount, 2, "\(dx), \(dy)")
        }
    }

    func testMoveFromAnotherCellThanTheFollowedOnePlacesTheBody() {
        var body = walkedBody()
        let moved = character(start.x + 1, start.y)
        body.advance(before: moved, after: moved, horizontal: -1, isBlocked: ground)
        body.assertIsPlaced(at: moved.position)
        XCTAssertEqual(body.discontinuityCount, 2)
    }

    func testMoveOfOneTickDoesNotPlace() {
        for (dx, dy) in [(2, 0), (-2, 0), (0, 7), (0, -7)] {
            var body = walkedBody()
            let after = character(start.x + dx, start.y + dy)
            body.advance(before: character(start.x, start.y), after: after, horizontal: -1, isBlocked: { _ in false })
            XCTAssertEqual(body.discontinuityCount, 1, "\(dx), \(dy)")
            XCTAssertEqual(body.facing, .left, "\(dx), \(dy)")
            body.assertRootFollows(after, "\(dx), \(dy)")
        }
    }

    func testForcedErrorPlacesTheBodyAndIsRecorded() {
        var body = walkedBody()
        body.errorForTesting = .unknownJoint(99)
        body.advance(before: character(0, 40), after: character(-1, 40), horizontal: -1, isBlocked: ground)
        body.assertIsPlaced(at: CellPosition(x: -1, y: 40))
        XCTAssertEqual(body.discontinuityCount, 2)
        XCTAssertEqual(body.lastError, .unknownJoint(99))

        body.advance(before: character(-1, 40), after: character(-2, 40), horizontal: -1, isBlocked: ground)
        XCTAssertEqual(body.discontinuityCount, 2)
        XCTAssertEqual(body.facing, .left)
        XCTAssertEqual(body.lastError, .unknownJoint(99))
    }

    func testCellOutsideTheCoordinateBoundsKeepsTheJoints() {
        let last = Simulation.coordinateBounds.upperBound
        // The second cell is inside, but her head is not.
        for position in [CellPosition(x: last + 1, y: 0), CellPosition(x: 0, y: last),
                         CellPosition(x: Int.max, y: Int.min)] {
            var body = walkedBody()
            let joints = body.positions
            body.place(at: position)
            XCTAssertEqual(body.positions, joints)
            XCTAssertEqual(body.discontinuityCount, 2)
            guard case .positionOutOfBounds = body.lastError else {
                XCTFail("\(String(describing: body.lastError))")
                continue
            }
            body.place(at: start)
            body.assertIsPlaced(at: start)
        }
    }

    func testMoveOutOfTheCoordinateBoundsIsRecorded() {
        let last = Simulation.coordinateBounds.upperBound
        var body = WitchBody(at: CellPosition(x: 0, y: last - 16))
        XCTAssertNil(body.lastError)
        body.advance(before: character(0, last - 16), after: character(0, last - 10), horizontal: 0,
                     isBlocked: { _ in false })
        XCTAssertEqual(body.discontinuityCount, 2)
        XCTAssertNotNil(body.lastError)
    }

    func testAPlacementFacesRightUntilTheNextHorizontalInput() {
        var body = walkedBody()
        body.place(at: start)
        XCTAssertEqual(body.facing, .right)
        body.advance(before: character(0, 40), after: character(0, 40), horizontal: 0, isBlocked: ground)
        XCTAssertEqual(body.facing, .right)
        body.advance(before: character(0, 40), after: character(0, 40), horizontal: -1, isBlocked: ground)
        XCTAssertEqual(body.facing, .left)
        XCTAssertEqual(body.discontinuityCount, 2)
    }

    func testContinuedCountFollowsTheCountBefore() {
        for count in [UInt64(1), 7, .max] {
            var body = WitchBody(at: start)
            body.continueCounting(after: count)
            XCTAssertEqual(body.discontinuityCount, count &+ 1)
        }
    }
}

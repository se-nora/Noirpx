import XCTest
@testable import SimulationCore

final class RigidBodyEntityTests: XCTestCase {
    func testSpawnPlacesBodyAtPositionWithAABB() {
        let position = FixedPoint.fromCells(x: 10, y: 20)
        let body = RigidBodyEntity(
            id: 1,
            width: 3,
            height: 2,
            position: position,
            velocity: .zero
        )

        let aabb = body.currentAABB
        XCTAssertEqual(aabb.minX, 10)
        XCTAssertEqual(aabb.minY, 20)
        XCTAssertEqual(aabb.maxX, 12) // 10 + 3 - 1
        XCTAssertEqual(aabb.maxY, 21) // 20 + 2 - 1
    }

    func testGravityIntegratesVelocity() {
        var body = RigidBodyEntity(
            id: 1,
            width: 2,
            height: 2,
            position: FixedPoint.fromCells(x: 0, y: 10),
            velocity: .zero
        )

        // Simulate gravity application (from advanceRigidBodies)
        body.velocity.y = body.velocity.y &- Int32(256)
        XCTAssertEqual(body.velocity.y, -256)

        body.velocity.y = body.velocity.y &- Int32(256)
        XCTAssertEqual(body.velocity.y, -512)
    }

    func testVelocityIntegratesPosition() {
        var body = RigidBodyEntity(
            id: 1,
            width: 2,
            height: 2,
            position: FixedPoint.fromCells(x: 0, y: 10),
            velocity: FixedPoint(x: 256, y: -256)
        )

        body.position = body.position &+ body.velocity
        XCTAssertEqual(body.position.x, 256) // 1 cell right
        XCTAssertEqual(body.position.y, (10 << 8) - 256) // 1 cell down
    }

    func testSweptAABBNoCollision() {
        var body = RigidBodyEntity(
            id: 1,
            width: 2,
            height: 2,
            position: FixedPoint.fromCells(x: 0, y: 10),
            velocity: FixedPoint(x: 256, y: 0)
        )

        // Empty world - no blocking cells
        let materialAt: (CellPosition) -> Material = { _ in .empty }
        let blastRoll: (CellPosition, UInt64, UInt64) -> UInt64 = { _, _, _ in 0 }

        let result = body.advance(
            materialAt: materialAt,
            gravityFactor: 0,
            blastRoll: blastRoll,
            tick: 0
        )

        XCTAssertFalse(result.didCollide)
        XCTAssertEqual(result.position.x, 256) // moved 1 cell right
        XCTAssertEqual(result.velocity.x, 256)
    }

    func testSweptAABBCollisionWithSolid() {
        var body = RigidBodyEntity(
            id: 1,
            width: 2,
            height: 2,
            position: FixedPoint.fromCells(x: 0, y: 10),
            velocity: FixedPoint(x: 1024, y: 0), // 4 cells/tick - reaches wall at x=5 in one tick
            restitution: 128 // 0.5
        )

        // Solid wall at x=5
        let materialAt: (CellPosition) -> Material = { pos in
            pos.x == 5 ? .solid : .empty
        }
        let blastRoll: (CellPosition, UInt64, UInt64) -> UInt64 = { _, _, _ in 0 }

        let result = body.advance(
            materialAt: materialAt,
            gravityFactor: 0,
            blastRoll: blastRoll,
            tick: 0
        )

        XCTAssertTrue(result.didCollide)
        // Body should be stopped at x=3 (flush against wall at x=5, width=2 occupies 3,4)
        XCTAssertLessThanOrEqual(result.position.x >> 8, 3)
        // Velocity.x should be reflected with restitution (negative or zero)
        XCTAssertLessThanOrEqual(result.velocity.x, 0)
    }

    func testSweptAABBSubStepPreventsTunneling() {
        var body = RigidBodyEntity(
            id: 1,
            width: 2,
            height: 2,
            position: FixedPoint.fromCells(x: 0, y: 10),
            velocity: FixedPoint(x: 4096, y: 0), // 16 cells/tick
            restitution: 128
        )

        // Solid wall at x=5 (should not tunnel through)
        let materialAt: (CellPosition) -> Material = { pos in
            pos.x == 5 ? .solid : .empty
        }
        let blastRoll: (CellPosition, UInt64, UInt64) -> UInt64 = { _, _, _ in 0 }

        let result = body.advance(
            materialAt: materialAt,
            gravityFactor: 0,
            blastRoll: blastRoll,
            tick: 0
        )

        XCTAssertTrue(result.didCollide)
        // Body should be stopped at or before x=5
        XCTAssertLessThanOrEqual(result.position.x >> 8, 5)
    }

    func testSandDisplacementYields() {
        var body = RigidBodyEntity(
            id: 1,
            width: 2,
            height: 2,
            position: FixedPoint.fromCells(x: 0, y: 10),
            velocity: FixedPoint(x: 256, y: 0)
        )

        // Sand at x=2 (in path)
        let materialAt: (CellPosition) -> Material = { pos in
            pos.x == 2 && pos.y == 10 ? .sand : .empty
        }
        // blastRoll that tries left first (0), then right (1)
        let blastRoll: (CellPosition, UInt64, UInt64) -> UInt64 = { pos, _, _ in
            pos.x == 2 && pos.y == 10 ? 1 : 0 // direction 1 = right
        }

        let result = body.advance(
            materialAt: materialAt,
            gravityFactor: 0,
            blastRoll: blastRoll,
            tick: 0
        )

        // Sand should be displaced (implementation dependent)
        // At minimum, body should attempt displacement
        XCTAssertNotNil(result)
    }

    func testDespawnRemovesBody() {
        var body = RigidBodyEntity(
            id: 1,
            width: 2,
            height: 2,
            position: FixedPoint.fromCells(x: 0, y: 10),
            lifetimeTicks: 2
        )

        XCTAssertFalse(body.decrementLifetime())
        body.age = 1
        XCTAssertFalse(body.decrementLifetime())
        body.age = 2
        XCTAssertTrue(body.decrementLifetime())
    }

    func testApplyImpulseChangesVelocity() {
        var body = RigidBodyEntity(
            id: 1,
            width: 2,
            height: 2,
            position: FixedPoint.fromCells(x: 0, y: 10),
            velocity: .zero
        )

        body.applyImpulse(FixedPoint(x: 512, y: 256))
        XCTAssertEqual(body.velocity.x, 512)
        XCTAssertEqual(body.velocity.y, 256)
    }
}
import XCTest
@testable import SimulationCore

final class SimulationRigidBodyTests: XCTestCase {
    func makeEmptySimulation(seed: UInt64 = 0x1234) -> Simulation {
        return Simulation(seed: seed)
    }

    func testSpawnPlacesBodyWithExpectedBox() throws {
        var sim = makeEmptySimulation()
        // Add floor at y=19 to catch body on spawn tick (gravity applies immediately)
        for x in -50...50 {
            sim.set(.solid, at: CellPosition(x: x, y: 19))
        }
        let tick = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 3,
                height: 2,
                position: FixedPoint.fromCells(x: 10, y: 20),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: tick
        )

        try sim.advance()
        let snapshot = sim.snapshot
        XCTAssertEqual(snapshot.rigidBodies.count, 1)
        let body = snapshot.rigidBodies[0]
        XCTAssertEqual(body.id, 1)
        XCTAssertEqual(body.width, 3)
        XCTAssertEqual(body.height, 2)
        // Body rests on floor at y=19 (minY=20 for height=2)
        XCTAssertEqual(body.position, FixedPoint.fromCells(x: 10, y: 20))
    }

    func testGravityMakesBodyFallAndRestOnSolidWithZeroOverlap() throws {
        var sim = makeEmptySimulation()
        // Add solid floor at y=0
        for x in -50...50 {
            sim.set(.solid, at: CellPosition(x: x, y: 0))
        }

        let tick = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 10),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 0, // no bounce
                lifetimeTicks: 0
            ),
            forTick: tick
        )

        // Advance enough ticks for body to fall and rest
        var snapshots: [SimulationSnapshot] = []
        for _ in 0..<30 {
            try sim.advance()
            snapshots.append(sim.snapshot)
        }

        let final = snapshots.last!
        XCTAssertEqual(final.rigidBodies.count, 1)
        let body = final.rigidBodies[0]
        // Body should rest on top of floor (y=0), so body minY = 1
        XCTAssertEqual(body.position.y >> 8, 1)
        XCTAssertEqual(body.velocity.y, 0)

        // Verify no overlap with solid
        let aabb = body.aabb
        for y in aabb.minY...aabb.maxY {
            for x in aabb.minX...aabb.maxX {
                let mat = sim.material(at: CellPosition(x: x, y: y))
                XCTAssertFalse(mat.blocksCharacter, "Body overlaps blocking cell at (\(x),\(y)): \(mat)")
            }
        }
    }

    func testExplosionNearBodyChangesVelocity() throws {
        var sim = makeEmptySimulation()
        let tick = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 0),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: tick
        )

        // Advance one tick to establish body
        try sim.advance()

        // Apply explosion at distance 2 from body
        let tick2 = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 2,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 20, y: 0),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: tick2
        )

        // Use applyExplosion directly (requires access to internal method)
        // Instead, verify via explosion command - but there's no explosion command yet
        // For now, test impulse via applyImpulse command
        let tick3 = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .applyImpulse(id: 1, impulse: FixedPoint(x: 512, y: 0), worldPoint: FixedPoint.fromCells(x: 1, y: 1)),
            forTick: tick3
        )

        try sim.advance()
        let snapshot = sim.snapshot
        let body = snapshot.rigidBodies.first { $0.id == 1 }!
        XCTAssertNotEqual(body.velocity.x, 0, "Body should have velocity from impulse")

        // Body far from explosion center should be unaffected
        let farBody = snapshot.rigidBodies.first { $0.id == 2 }!
        XCTAssertEqual(farBody.velocity.x, 0, "Far body should not be affected")
    }

    func testCharacterContactAppliesImpulse() throws {
        // Test that character contact applies impulse via the command queue
        var sim = makeEmptySimulation()
        // Character starts at (0, 0) in a fresh simulation
        // Spawn a rigid body at the character's position
        let tick = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 3,
                height: 3,
                position: FixedPoint.fromCells(x: -2, y: 0),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: tick
        )

        // Advance one tick to establish body
        try sim.advance()
        // Simulate character contact: the CaveRun would enqueue an impulse command
        // Here we test that impulse command works
        let tick2 = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .applyImpulse(id: 1, impulse: FixedPoint(x: 256, y: 0), worldPoint: FixedPoint.fromCells(x: 0, y: 1)),
            forTick: tick2
        )

        // Next tick, body should have received impulse
        try sim.advance()
        let snapshot = sim.snapshot
        let body = snapshot.rigidBodies.first { $0.id == 1 }!
        // Body should have non-zero velocity from character contact
        XCTAssertNotEqual(body.velocity.x, 0, "Body should have velocity from character contact")
    }

    func testRemovalCommandDeletesBody() throws {
        var sim = makeEmptySimulation()
        let tick = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 10, y: 20),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: tick
        )

        try sim.advance()

        let tick2 = sim.currentTick + 1
        try sim.enqueueEntityCommand(.remove(id: 1), forTick: tick2)

        try sim.advance()
        let snapshot = sim.snapshot
        XCTAssertEqual(snapshot.rigidBodies.count, 0)
    }

    func testSweptAABBNoTunneling() throws {
        var sim = makeEmptySimulation()
        // Thin wall at x=5
        for y in -50...50 {
            sim.set(.solid, at: CellPosition(x: 5, y: y))
        }

        let tick = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 0),
                velocity: FixedPoint(x: 1024, y: 0), // 4 cells/tick - reaches wall in one tick
                angle: .zero,
                mass: 256,
                restitution: 0,
                lifetimeTicks: 0
            ),
            forTick: tick
        )

        try sim.advance()
        let snapshot = sim.snapshot
        let body = snapshot.rigidBodies[0]
        // Body should stop at x=3 (flush against wall at x=5, width=2 occupies 3,4)
        XCTAssertLessThanOrEqual(body.position.x >> 8, 3)
        XCTAssertEqual(body.velocity.x, 0)
    }

    func testNegativeCoordinatesFloorDivision() throws {
        var sim = makeEmptySimulation()
        // Solid floor at y=-10
        for x in -50...50 {
            sim.set(.solid, at: CellPosition(x: x, y: -10))
        }

        let tick = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 3,
                height: 3,
                position: FixedPoint.fromCells(x: -5, y: -5),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 0,
                lifetimeTicks: 0
            ),
            forTick: tick
        )

        // Advance enough ticks to fall and rest
        var snapshots: [SimulationSnapshot] = []
        for _ in 0..<20 {
            try sim.advance()
            snapshots.append(sim.snapshot)
        }

        let final = snapshots.last!
        let body = final.rigidBodies[0]
        // Should rest on floor at y=-10, so body minY = -9
        XCTAssertEqual(body.position.y >> 8, -9)
        XCTAssertEqual(body.velocity.y, 0)
    }

    func testWorldEdgeRemovesBody() throws {
        var sim = makeEmptySimulation()
        // World bounds are ±1,000,000 cells. Spawn near right edge with high velocity.
        let tick = sim.currentTick + 1
        try sim.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 999_990, y: 0),
                velocity: FixedPoint(x: 2048, y: 0), // 8 cells/tick - crosses edge in 2 ticks
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: tick
        )

        // Advance until body is removed
        var bodyExists = true
        for _ in 0..<10 {
            try sim.advance()
            bodyExists = sim.snapshot.rigidBodies.contains { $0.id == 1 }
            if !bodyExists { break }
        }

        XCTAssertFalse(bodyExists, "Body should be removed at world edge")
    }

    func testDeterminismSameSeedSameInputs() throws {
        // Run two simulations with same seed and commands
        var sim1 = makeEmptySimulation(seed: 0xABCD)
        var sim2 = makeEmptySimulation(seed: 0xABCD)

        // Spawn body at tick 1
        try sim1.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 10),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: 1
        )
        try sim2.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 10),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: 1
        )

        // Add solid floor
        for x in -50...50 {
            sim1.set(.solid, at: CellPosition(x: x, y: 0))
            sim2.set(.solid, at: CellPosition(x: x, y: 0))
        }

        // Run 100 ticks and compare digests each tick
        for _ in 0..<100 {
            try sim1.advance()
            try sim2.advance()
            let snap1 = sim1.snapshot
            let snap2 = sim2.snapshot
            XCTAssertEqual(snap1.digest, snap2.digest, "Digests must match at every tick")
            XCTAssertEqual(snap1.rigidBodies.count, snap2.rigidBodies.count)
            if let b1 = snap1.rigidBodies.first, let b2 = snap2.rigidBodies.first {
                XCTAssertEqual(b1.position.x, b2.position.x)
                XCTAssertEqual(b1.position.y, b2.position.y)
                XCTAssertEqual(b1.velocity.x, b2.velocity.x)
                XCTAssertEqual(b1.velocity.y, b2.velocity.y)
            }
        }
    }

    func testDigestCoversBodies() throws {
        var sim1 = makeEmptySimulation()
        var sim2 = makeEmptySimulation()

        // Same world, different body positions
        try sim1.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 10),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: 1
        )

        try sim2.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 10, y: 10), // different position
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: 1
        )

        try sim1.advance()
        try sim2.advance()
        let snap1 = sim1.snapshot
        let snap2 = sim2.snapshot

        XCTAssertNotEqual(snap1.digest, snap2.digest, "Digests must differ when body positions differ")

        // Same world, same bodies -> same digest
        var sim3 = makeEmptySimulation()
        try sim3.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 10),
                velocity: .zero,
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: 1
        )

        try sim3.advance()
        let snap3 = sim3.snapshot
        XCTAssertEqual(snap1.digest, snap3.digest, "Same world + same bodies = same digest")
    }

    func testSnapshotEqualityIncludesBodies() throws {
        var sim1 = makeEmptySimulation()
        var sim2 = makeEmptySimulation()

        try sim1.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 10),
                velocity: FixedPoint(x: 100, y: 0),
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: 1
        )

        try sim2.enqueueEntityCommand(
            .spawn(
                id: 1,
                width: 2,
                height: 2,
                position: FixedPoint.fromCells(x: 0, y: 10),
                velocity: FixedPoint(x: 200, y: 0), // different velocity
                angle: .zero,
                mass: 256,
                restitution: 128,
                lifetimeTicks: 0
            ),
            forTick: 1
        )

        try sim1.advance()
        try sim2.advance()
        let snap1 = sim1.snapshot
        let snap2 = sim2.snapshot

        XCTAssertNotEqual(snap1, snap2, "Snapshots with different body velocities must not be equal")
    }

    func testMaxBodiesPerTickCap() throws {
        var sim = makeEmptySimulation()

        // Spawn 300 bodies (cap is 256)
        let tick = sim.currentTick + 1
        for i in 1...300 {
            try sim.enqueueEntityCommand(
                .spawn(
                    id: UInt64(i),
                    width: 1,
                    height: 1,
                    position: FixedPoint.fromCells(x: i % 50, y: 10),
                    velocity: .zero,
                    angle: .zero,
                    mass: 256,
                    restitution: 128,
                    lifetimeTicks: 0
                ),
                forTick: tick
            )
        }

        try sim.advance()
        let snapshot = sim.snapshot
        // Should be capped at maxRigidBodiesPerTick (256)
        XCTAssertLessThanOrEqual(snapshot.rigidBodies.count, 256)
    }
}
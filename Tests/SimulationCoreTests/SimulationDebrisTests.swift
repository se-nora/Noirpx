import XCTest
@testable import SimulationCore

final class SimulationDebrisTests: XCTestCase {

    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    // MARK: - Explosion Spawn Tests

    func testExplosionSpawnsDebrisOnEmptyDestruction() {
        var sim = Simulation(seed: 42)
        // Place sand in a ring around center
        for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1),(2,0),(-2,0),(0,2),(0,-2)] {
            sim.set(.sand, at: p(dx, dy))
        }
        // Solid at (0,1) and (0,2) to block
        sim.set(.solid, at: p(0, 1))
        sim.set(.solid, at: p(0, 2))

        // Advance to trigger explosion
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let result = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 100),
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // Some sand should be destroyed to .empty, spawning debris
        // Fire/steam conversions don't spawn debris
        let destroyedToEmpty = result.destroyed.filter { sim.material(at: $0) == .empty }
        XCTAssertGreaterThan(destroyedToEmpty.count, 0, "Some cells should be destroyed to empty")

        // Debris should be spawned
        let snapshot = sim.snapshot
        XCTAssertGreaterThan(snapshot.debris.count, 0, "Debris particles should be spawned")
        // Each debris should carry a material that was destroyed
        for d in snapshot.debris {
            XCTAssertNotEqual(d.material, .empty, "Debris should carry non-empty material")
        }
    }

    func testExplosionFireSteamConversionsSpawnNoDebris() {
        var sim = Simulation(seed: 42)
        // A filled block: some of its cells burn, the rest are emptied.
        for dy in -2...2 {
            for dx in -2...2 {
                sim.set(.sand, at: p(dx, dy))
            }
        }

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let result = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 2, power: 200),
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // Debris count should be <= cells destroyed to .empty
        let destroyedToEmpty = result.destroyed.filter { sim.material(at: $0) == .empty }
        XCTAssertLessThanOrEqual(sim.snapshot.debris.count, destroyedToEmpty.count,
                                 "Fire/steam conversions must not spawn debris")
        XCTAssertTrue(result.destroyed.contains { [.fire, .steam].contains(sim.material(at: $0)) },
                      "The blast must convert at least one cell")
    }

    // MARK: - Conservation Tests

    func testDebrisConservationAcrossExplosion() throws {
        var sim = Simulation(seed: 123)
        // Place a known amount of sand
        for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1),(2,0),(-2,0),(0,2),(0,-2),
                         (1,1),(-1,1),(1,-1),(-1,-1)] {
            sim.set(.sand, at: p(dx, dy))
        }

        // Trigger explosion
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 150),
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // What the blast left in the grid plus what it threw stays the same
        // until all debris has landed (lifetime = 120).
        let spawned = sim.snapshot.debris.count
        XCTAssertGreaterThan(spawned, 0)
        XCTAssertTrue(sim.snapshot.debris.allSatisfy { $0.material == .sand })
        let sand = countMaterial(in: sim, .sand) + spawned
        for tick in 1...150 {
            try sim.advance()
            XCTAssertEqual(countMaterial(in: sim, .sand) + sim.snapshot.debris.count, sand, "tick \(tick)")
        }
        XCTAssertTrue(sim.snapshot.debris.isEmpty)
    }

    func testDebrisConservationNoDuplication() throws {
        var sim = Simulation(seed: 456)
        sim.set(.sand, at: p(1, 0))
        sim.set(.sand, at: p(-1, 0))
        sim.set(.solid, at: p(0, 1)) // Block vertical

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 2, power: 200),
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // Advance to let debris land (lifetime = 120)
        for _ in 0..<150 {
            try sim.advance()
        }

        let finalSand = countMaterial(in: sim, .sand)
        // Only 2 sand placed, should not duplicate
        XCTAssertLessThanOrEqual(finalSand, 2, "No duplication of material")
    }

    // MARK: - Determinism Tests

    func testDebrisSpawnDeterminism() throws {
        // Same seed, same setup, same explosion -> identical debris
        func runExplosion(seed: UInt64) -> ([DebrisParticleSnapshot], [CellPosition]) {
            var sim = Simulation(seed: seed)
            for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1)] {
                sim.set(.sand, at: p(dx, dy))
            }
            var exploded: Set<CellPosition> = []
            var blastCount = 0
            _ = sim.applyExplosion(
                input: ExplosionInput(center: p(0, 0), radius: 2, power: 150),
                tick: 1,
                explodedCells: &exploded,
                blastCellCount: &blastCount
            )
            return (sim.snapshot.debris, Array(sim.snapshot.debris.map { $0.cell }))
        }

        let (debrisA, cellsA) = runExplosion(seed: 999)
        let (debrisB, cellsB) = runExplosion(seed: 999)

        XCTAssertEqual(debrisA.count, debrisB.count, "Debris count must be deterministic")
        for i in 0..<debrisA.count {
            XCTAssertEqual(debrisA[i].id, debrisB[i].id, "Debris IDs must match")
            XCTAssertEqual(debrisA[i].material, debrisB[i].material, "Materials must match")
            XCTAssertEqual(debrisA[i].cell, debrisB[i].cell, "Positions must match")
            XCTAssertEqual(debrisA[i].velocity, debrisB[i].velocity, "Velocities must match")
        }
        XCTAssertEqual(Set(cellsA), Set(cellsB), "Spawn cells must match")
    }

    func testReplayDigestEqualityWithDebris() throws {
        // Two identical runs (same seed + commands) must produce identical digests
        // Debris is excluded from digest, so digests should match even with debris
        func runSimulation(seed: UInt64) -> UInt64 {
            var sim = Simulation(seed: seed)
            for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1),(2,0),(-2,0)] {
                sim.set(.sand, at: p(dx, dy))
            }
            var exploded: Set<CellPosition> = []
            var blastCount = 0
            _ = sim.applyExplosion(
                input: ExplosionInput(center: p(0, 0), radius: 3, power: 100),
                tick: 1,
                explodedCells: &exploded,
                blastCellCount: &blastCount
            )
            // Advance a few ticks
            for _ in 0..<10 {
                try! sim.advance()
            }
            return sim.snapshot.digest
        }

        let digestA = runSimulation(seed: 777)
        let digestB = runSimulation(seed: 777)

        XCTAssertEqual(digestA, digestB, "Digests must match across identical runs (debris excluded from digest)")
    }

    func testDigestExcludesDebris() throws {
        // Snapshot with debris should have same digest as same world without debris
        var sim = Simulation(seed: 888)
        for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1)] {
            sim.set(.sand, at: p(dx, dy))
        }
        var exploded: Set<CellPosition> = []
        var blastCount = 0
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 2, power: 150),
            tick: 1,
            explodedCells: &exploded,
            blastCellCount: &blastCount
        )

        // Advance to generate debris
        for _ in 0..<5 {
            try! sim.advance()
        }

        let snapshot = sim.snapshot
        XCTAssertFalse(snapshot.debris.isEmpty, "The comparison needs debris to leave out")
        let withoutDebris = SimulationSnapshot(
            tick: snapshot.tick, seed: snapshot.seed, randomState: snapshot.randomState,
            chunks: snapshot.chunks, blastFlash: snapshot.blastFlash,
            projectiles: snapshot.projectiles, debris: [], rigidBodies: snapshot.rigidBodies)
        XCTAssertEqual(snapshot.digest, withoutDebris.digest)
        XCTAssertEqual(SimulationSnapshot.digestVersion, 22, "Digest version must be 22")
    }

    // MARK: - Boundary Tests

    func testChunkEdgeNegativeCoordsBlastWithDebris() throws {
        // Blast at negative coordinates
        var sim = Simulation(seed: 1)
        for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1)] {
            sim.set(.sand, at: p(dx - 1000, dy))
        }
        var exploded: Set<CellPosition> = []
        var blastCount = 0
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(-1000, 0), radius: 2, power: 150),
            tick: 1,
            explodedCells: &exploded,
            blastCellCount: &blastCount
        )
        for _ in 0..<150 {
            try! sim.advance()
        }
        // Should not crash, debris should land
        let finalSand = countMaterial(in: sim, .sand)
        XCTAssertGreaterThan(finalSand, 0, "Sand should be conserved at negative coords")
    }

    func testChunkEdgePositiveCoordsBlastWithDebris() throws {
        // Blast at positive chunk boundary
        var sim = Simulation(seed: 2)
        for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1)] {
            sim.set(.sand, at: p(dx + 1000, dy))
        }
        var exploded: Set<CellPosition> = []
        var blastCount = 0
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(1000, 0), radius: 2, power: 150),
            tick: 1,
            explodedCells: &exploded,
            blastCellCount: &blastCount
        )
        for _ in 0..<150 {
            try! sim.advance()
        }
        let finalSand = countMaterial(in: sim, .sand)
        XCTAssertGreaterThan(finalSand, 0, "Sand should be conserved at positive coords")
    }

    // MARK: - Cap Tests

    func testExplosionChainDepthAndBlastCapStillBound() {
        var sim = Simulation(seed: 3)
        // Large chain of gunpowder
        for x in -50..<50 {
            sim.set(.gunpowder, at: p(x, 0))
        }
        var exploded: Set<CellPosition> = []
        var blastCount = 0
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 5, power: 200),
            tick: 1,
            explodedCells: &exploded,
            blastCellCount: &blastCount
        )
        // Chain depth should be bounded by maxChainDepth (8)
        // Blast cells bounded by maxBlastCellsPerTick (512)
        XCTAssertLessThanOrEqual(blastCount, 512, "Blast cells should not exceed maxBlastCellsPerTick")
        // Live debris bounded by maxLiveDebris (512)
        let snapshot = sim.snapshot
        XCTAssertLessThanOrEqual(snapshot.debris.count, maxLiveDebris, "Live debris should not exceed maxLiveDebris")
    }

    func testExplosionThrowsDebrisUpToTheFlyingLimit() {
        var sim = Simulation(seed: 4)
        // Place many cells to destroy
        for x in -10..<10 {
            for y in -10..<10 {
                sim.set(.sand, at: p(x, y))
            }
        }
        var exploded: Set<CellPosition> = []
        var blastCount = 0
        func blast(tick: UInt64) -> [UInt64] {
            _ = sim.applyExplosion(
                input: ExplosionInput(center: p(0, 0), radius: 15, power: 500),
                tick: tick,
                explodedCells: &exploded,
                blastCellCount: &blastCount
            )
            return sim.snapshot.debris.map(\.id)
        }
        let ids = Array(1...UInt64(maxDebrisPerExplosion))
        XCTAssertEqual(blast(tick: 1), ids)

        // While all of it is flying, a second blast throws nothing.
        for x in -10..<10 {
            sim.set(.sand, at: p(x, 0))
        }
        exploded = []
        blastCount = 0
        XCTAssertEqual(blast(tick: 2), ids)
        XCTAssertEqual(sim.debrisState.nextId, UInt64(maxDebrisPerExplosion) + 1)
    }

    // MARK: - Helpers

    private func countMaterial(in sim: Simulation, _ material: Material) -> Int {
        sim.snapshot.fullChunks.reduce(0) { sum, chunk in
            sum + chunk.cells.filter { $0 == material }.count
        }
    }
}
import XCTest
@testable import SimulationCore

/// Digest invariance: `SimulationSnapshot.digest` must be unchanged after building
/// an incremental snapshot, and identical across runs with the same seed.
final class SnapshotDigestTests: XCTestCase {

    func testDigestUnchangedAfterIncrementalSnapshot() throws {
        var sim = Simulation(seed: 7)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 50, y: 50), material: .sand))
        try sim.advance()
        let digestBefore = sim.snapshot.digest

        // Build incremental snapshot (reads dirtyChunks / removedChunksThisTick without draining)
        _ = sim.snapshot
        _ = sim.incrementalSnapshot

        // Full snapshot must remain digest-identical
        let digestAfter = sim.snapshot.digest
        XCTAssertEqual(digestBefore, digestAfter,
            "Digest must be invariant across incremental snapshot construction")
    }

    func testDigestSameSeedAcrossIncrementalCalls() throws {
        var sim1 = Simulation(seed: 99)
        var sim2 = Simulation(seed: 99)
        for _ in 0..<20 {
            try sim1.advance()
            try sim2.advance()
            let d1 = sim1.snapshot.digest
            let d2 = sim2.snapshot.digest
            XCTAssertEqual(d1, d2, "Same seed must produce identical digests")
            // Build incremental on both; digests must stay in sync
            _ = sim1.snapshot
            _ = sim1.incrementalSnapshot
            _ = sim2.snapshot
            _ = sim2.incrementalSnapshot
            XCTAssertEqual(sim1.snapshot.digest, sim2.snapshot.digest,
                "Digests must stay identical after incremental snapshot on both sims")
        }
    }

    func testDigestDifferentSeedsDiffer() throws {
        var simA = Simulation(seed: 1)
        var simB = Simulation(seed: 2)
        try simA.advance()
        try simB.advance()
        _ = simA.snapshot
        _ = simA.incrementalSnapshot
        _ = simB.snapshot
        _ = simB.incrementalSnapshot
        XCTAssertNotEqual(simA.snapshot.digest, simB.snapshot.digest,
            "Different seeds should produce different digests")
    }

    /// Digest invariance: incremental snapshot construction must produce
    /// identical digest to a full-copy baseline for the same world state.
    func testDigestInvariance() throws {
        let seeds: [UInt64] = [1, 7, 42, 99, 123, 456, 789, 1024, 31415, 27182]
        for seed in seeds {
            // Build incremental simulation
            var simInc = Simulation(seed: seed)
            for _ in 0..<100 {
                try simInc.advance()
                _ = simInc.snapshot
                _ = simInc.incrementalSnapshot
            }
            let digestInc = simInc.snapshot.digest

            // Build full-copy baseline from fresh simulation (empty cache -> full copy on first tick)
            var simFull = Simulation(seed: seed)
            for _ in 0..<100 {
                try simFull.advance()
            }
            // New simulation has empty cache, so first snapshot is full copy
            let digestFull = simFull.snapshot.digest

            XCTAssertEqual(digestInc, digestFull,
                "Seed \(seed): Incremental digest must equal full-copy baseline")
        }
    }

    /// chunk(at:) returns correct chunk for present positions and nil for absent.
    func testChunkAtLookup() throws {
        var sim = Simulation(seed: 7)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 50, y: 50), material: .sand))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 150, y: 150), material: .water))
        try sim.advance()

        let snapshot = sim.snapshot
        let chunk00 = snapshot.chunk(at: ChunkPosition(x: 0, y: 0))
        let chunk22 = snapshot.chunk(at: ChunkPosition(x: 2, y: 2))
        let chunkMissing = snapshot.chunk(at: ChunkPosition(x: 5, y: 5))

        XCTAssertNotNil(chunk00, "Chunk at (0,0) should exist (sand at 50,50)")
        XCTAssertNotNil(chunk22, "Chunk at (2,2) should exist (water at 150,150)")
        XCTAssertNil(chunkMissing, "Chunk at (5,5) should not exist")
    }
}

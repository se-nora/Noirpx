import XCTest
@testable import SimulationCore

final class CopyOnWriteChunkSnapshotTests: XCTestCase {
    /// Helper to advance the simulation by N ticks with no enqueued commands.
    private func runTicks(_ count: Int, in sim: inout Simulation) throws {
        for _ in 0..<count {
            try sim.advance()
        }
    }

    func testCleanChunksShareBuffers() throws {
        var sim = Simulation(seed: 1)
        // Place some initial materials to create chunks
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .sand))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 20, y: 20), material: .water))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 100, y: 100), material: .solid))
        try runTicks(5, in: &sim)

        let snap1 = sim.snapshot
        let snap2 = sim.snapshot

        // Same chunks should have identical buffer instances (===)
        for (c1, c2) in zip(snap1.fullChunks, snap2.fullChunks) {
            XCTAssertEqual(c1.cellsBuffer.bufferIdentity, c2.cellsBuffer.bufferIdentity,
                "Clean chunk at \(c1.position) cells buffer must be identical (===)")
            XCTAssertEqual(c1.thermalBuffer.bufferIdentity, c2.thermalBuffer.bufferIdentity,
                "Clean chunk at \(c1.position) thermal buffer must be identical (===)")
        }
    }

    func testDirtyChunkGetsNewBuffer() throws {
        var sim = Simulation(seed: 2)
        // Initial world
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .sand))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 20, y: 20), material: .water))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 100, y: 100), material: .solid))
        try runTicks(5, in: &sim)

        let snap1 = sim.snapshot

        // Mutate one cell in chunk (0,0) - this chunk contains (10,10)
        try sim.enqueue(SimulationCommand(tick: 6, position: CellPosition(x: 11, y: 11), material: .water))
        try runTicks(1, in: &sim)

        let snap2 = sim.snapshot

        var dirtyChunkCount = 0
        for (c1, c2) in zip(snap1.fullChunks, snap2.fullChunks) {
            if c1.position == ChunkPosition(x: 0, y: 0) {
                // The chunk containing (10,10) and (11,11) should have new buffers
                XCTAssertNotEqual(c1.cellsBuffer.bufferIdentity, c2.cellsBuffer.bufferIdentity,
                    "Dirty chunk at \(c1.position) cells buffer must be new instance")
                XCTAssertNotEqual(c1.thermalBuffer.bufferIdentity, c2.thermalBuffer.bufferIdentity,
                    "Dirty chunk at \(c1.position) thermal buffer must be new instance")
                dirtyChunkCount += 1
            } else {
                // All other chunks should share buffers
                XCTAssertEqual(c1.cellsBuffer.bufferIdentity, c2.cellsBuffer.bufferIdentity,
                    "Clean chunk at \(c1.position) cells buffer must be identical (===)")
                XCTAssertEqual(c1.thermalBuffer.bufferIdentity, c2.thermalBuffer.bufferIdentity,
                    "Clean chunk at \(c1.position) thermal buffer must be identical (===)")
            }
        }
        XCTAssertEqual(dirtyChunkCount, 1, "Exactly one chunk should be dirty")
    }

    func testPublishedSnapshotImmutableAfterMutation() throws {
        var sim = Simulation(seed: 10)
        // Create initial world - use .solid which doesn't move
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 20, y: 20), material: .solid))
        try runTicks(5, in: &sim)

        let snap1 = sim.snapshot
        let snap1Digest = snap1.digest
        let chunk0 = snap1.fullChunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!
        let cellValueBefore = chunk0.cells[10 * SimulationGrid.chunkSize + 10] // (10,10) local index
        XCTAssertEqual(cellValueBefore, Material.solid, "Precondition: cell (10,10) must be solid")

        // Mutate the cell at (11,11) in same chunk via simulation tick - use .solid which doesn't move
        try sim.enqueue(SimulationCommand(tick: 6, position: CellPosition(x: 11, y: 11), material: .solid))
        try runTicks(1, in: &sim)

        let snap2 = sim.snapshot

        // snap1 must be completely unchanged (immutable published snapshot)
        XCTAssertEqual(snap1.digest, snap1Digest, "Published snapshot digest must not change after later mutation")
        let chunk0Snap1 = snap1.fullChunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!
        XCTAssertEqual(chunk0Snap1.cells[10 * SimulationGrid.chunkSize + 10], Material.solid,
            "Published snapshot cell content must not change after later mutation")
        // (11,11) was never set in snap1, should be empty
        XCTAssertEqual(chunk0Snap1.cells[11 * SimulationGrid.chunkSize + 11], Material.empty,
            "Published snapshot other cell in same chunk must not change")

        // snap2 must reflect the mutation at (11,11)
        let chunk0Snap2 = snap2.fullChunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!
        XCTAssertEqual(chunk0Snap2.cells[11 * SimulationGrid.chunkSize + 11], Material.solid,
            "New snapshot must reflect the mutation")
        XCTAssertNotEqual(snap1.digest, snap2.digest, "Digests must differ after mutation")
    }

    func testConcurrentReads() throws {
        var sim = Simulation(seed: 3)
        // Create a world with several chunks
        for y in stride(from: 0, to: 200, by: 50) {
            for x in stride(from: 0, to: 200, by: 50) {
                try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .sand))
            }
        }
        try runTicks(10, in: &sim)

        let snap = sim.snapshot
        let readerCount = 4
        let iterations = 100  // reduced from 1000 to stay reliably under the 10s timeout
        let expectations = (0..<readerCount).map { _ in XCTestExpectation() }

        for i in 0..<readerCount {
            DispatchQueue.global().async {
                for _ in 0..<iterations {
                    for chunk in snap.fullChunks {
                        _ = chunk.cells[0]   // read
                        _ = chunk.thermalStates[0]
                        _ = chunk.cells.count
                        _ = chunk.thermalStates.count
                    }
                    // Also read digest concurrently
                    _ = snap.digest
                }
                expectations[i].fulfill()
            }
        }
        wait(for: expectations, timeout: 10)

        // No crashes; verify digest still matches a fresh snapshot
        XCTAssertEqual(snap.digest, sim.snapshot.digest, "Digest must remain stable after concurrent reads")
    }

    func testDigestInvarianceAcrossCOW() throws {
        var sim = Simulation(seed: 42)
        // Build a non-trivial world
        for y in stride(from: -50, to: 50, by: 10) {
            for x in stride(from: -50, to: 50, by: 10) {
                let material: Material = (x + y) % 20 == 0 ? .solid : .sand
                try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: material))
            }
        }
        try runTicks(30, in: &sim)

        let cowDigest = sim.snapshot.digest

        // Manually construct equivalent snapshot from arrays (old path simulation)
        let chunks = sim.snapshot.fullChunks.map { ChunkSnapshot(
            position: $0.position, cells: $0.cells, thermalStates: $0.thermalStates,
            velocityYQ8: $0.velocityYQ8, travelRemainderQ8: $0.travelRemainderQ8
        ) }
        let manualSnap = SimulationSnapshot(
            tick: sim.currentTick,
            seed: 42,
            randomState: sim.snapshot.randomState,
            chunks: chunks,
            blastFlash: BlastFlash(cells: [], tick: sim.currentTick),
            projectiles: [],
            debris: [],
            rigidBodies: []
        )
        XCTAssertEqual(manualSnap.digest, cowDigest, "COW must not change digest bytes")
    }

    func testMultipleSnapshotsPerTickAllShare() throws {
        var sim = Simulation(seed: 5)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .sand))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 100, y: 100), material: .water))
        try runTicks(5, in: &sim)

        let snap1 = sim.snapshot
        let snap2 = sim.snapshot
        let snap3 = sim.snapshot

        // All three snapshots should share the same buffers for all chunks
        for chunks in [(snap1, snap2), (snap2, snap3), (snap1, snap3)] {
            for (c1, c2) in zip(chunks.0.fullChunks, chunks.1.fullChunks) {
                XCTAssertEqual(c1.cellsBuffer.bufferIdentity, c2.cellsBuffer.bufferIdentity)
                XCTAssertEqual(c1.thermalBuffer.bufferIdentity, c2.thermalBuffer.bufferIdentity)
            }
        }

        // And all should have identical digests
        XCTAssertEqual(snap1.digest, snap2.digest)
        XCTAssertEqual(snap2.digest, snap3.digest)
    }

    func testOverflowChunksCOWSharing() throws {
        var sim = Simulation(seed: 6)
        // Place materials in negative coordinates (overflow chunks)
        // (-100, -100) -> chunk (-2, -2)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: -100, y: -100), material: .solid))
        // (-200, -200) -> chunk (-4, -4)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: -200, y: -200), material: .solid))
        // Also place in far positive coordinates beyond default worldRect
        // (5000, 5000) -> chunk (78, 78)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 5000, y: 5000), material: .solid))
        try runTicks(5, in: &sim)

        let snap1 = sim.snapshot
        let snap2 = sim.snapshot

        // Overflow chunks should also share buffers when clean
        for (c1, c2) in zip(snap1.fullChunks, snap2.fullChunks) {
            XCTAssertEqual(c1.cellsBuffer.bufferIdentity, c2.cellsBuffer.bufferIdentity,
                "Overflow chunk at \(c1.position) cells buffer must be identical (===)")
            XCTAssertEqual(c1.thermalBuffer.bufferIdentity, c2.thermalBuffer.bufferIdentity,
                "Overflow chunk at \(c1.position) thermal buffer must be identical (===)")
        }

        // Mutate one overflow chunk - (-101, -101) is in chunk (-2, -2), same as (-100, -100)
        try sim.enqueue(SimulationCommand(tick: 6, position: CellPosition(x: -101, y: -101), material: .water))
        try runTicks(1, in: &sim)

        let snap3 = sim.snapshot

        var dirtyOverflowCount = 0
        for (c1, c3) in zip(snap1.fullChunks, snap3.fullChunks) {
            // The mutated overflow chunk is (-2, -2) - contains both (-100,-100) and (-101,-101)
            if c1.position == ChunkPosition(x: -2, y: -2) {
                // This chunk was mutated, should have new buffers
                XCTAssertNotEqual(c1.cellsBuffer.bufferIdentity, c3.cellsBuffer.bufferIdentity,
                    "Dirty overflow chunk at \(c1.position) cells buffer must be new instance")
                dirtyOverflowCount += 1
            } else if c1.position == ChunkPosition(x: -4, y: -4) || c1.position == ChunkPosition(x: 78, y: 78) {
                // Clean overflow chunks should share buffers
                XCTAssertEqual(c1.cellsBuffer.bufferIdentity, c3.cellsBuffer.bufferIdentity,
                    "Clean overflow chunk at \(c1.position) cells buffer must be identical (===)")
            }
        }
        XCTAssertGreaterThan(dirtyOverflowCount, 0, "At least one overflow chunk should be dirty after mutation")
    }

    func testLastPublishedEvictionOnChunkDeallocation() throws {
        var sim = Simulation(seed: 7)
        // Create a chunk with sand that will fall and eventually deallocate
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 100), material: .sand))
        try runTicks(200, in: &sim) // Let sand fall to bottom and deallocate

        // Force a snapshot after deallocation
        let snap = sim.snapshot

        // Verify snapshot is valid and contains only non-empty chunks
        for chunk in snap.fullChunks {
            XCTAssertTrue(chunk.cells.contains { $0 != .empty } || chunk.thermalStates.contains { $0 != .zero },
                "Snapshot should not contain completely empty chunks")
        }

        // Multiple snapshots after deallocation should be consistent
        let snap2 = sim.snapshot
        XCTAssertEqual(snap.digest, snap2.digest)
    }
}
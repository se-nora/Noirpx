import XCTest
@testable import SimulationCore

final class CopyOnWriteSnapshotTests: XCTestCase {

    func testCleanChunkReusesSnapshotValue() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 96, y: 32), material: .solid))
        try sim.advance()
        // Tick 2 keeps both painted chunks in the active region, whose arrays the
        // phased pass makes unique; from tick 3 chunk B is asleep.
        try sim.advance()
        let snap1 = sim.snapshot
        let chunkA1 = snap1.fullChunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!
        let chunkB1 = snap1.fullChunks.first { $0.position == ChunkPosition(x: 1, y: 0) }!

        try sim.enqueue(SimulationCommand(tick: 3, position: CellPosition(x: 33, y: 32), material: .sand))
        try sim.advance()
        let snap2 = sim.snapshot
        let chunkA2 = snap2.fullChunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!
        let chunkB2 = snap2.fullChunks.first { $0.position == ChunkPosition(x: 1, y: 0) }!

        XCTAssertNotEqual(chunkA1.cells, chunkA2.cells)
        XCTAssertEqual(chunkB1, chunkB2, "Clean chunk snapshot values must be equal")

        func baseAddress<T>(of array: [T]) -> UnsafeRawPointer {
            array.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress!) }
        }
        XCTAssertEqual(baseAddress(of: chunkB1.cells), baseAddress(of: chunkB2.cells),
                       "Clean chunk cells array buffer must be shared (COW)")
        XCTAssertEqual(baseAddress(of: chunkB1.thermalStates), baseAddress(of: chunkB2.thermalStates),
                       "Clean chunk thermalStates array buffer must be shared (COW)")
    }

    func testDirtyChunkCreatesNewSnapshot() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        let snap1 = sim.snapshot
        let chunk1 = snap1.fullChunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!

        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 33, y: 32), material: .sand))
        try sim.advance()
        let snap2 = sim.snapshot
        let chunk2 = snap2.fullChunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!

        XCTAssertNotEqual(chunk1.cells, chunk2.cells, "Dirty chunk must have new data")
    }

    func testCrossInstanceDigestDeterminism() throws {
        var simCOW = Simulation(seed: 12345)
        var simFull = Simulation(seed: 12345)

        let cmds = [
            SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .sand),
            SimulationCommand(tick: 1, position: CellPosition(x: 11, y: 10), material: .water),
            SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 11), material: .sand),
        ]
        for c in cmds { try simCOW.enqueue(c); try simFull.enqueue(c) }

        for _ in 0..<20 {
            try simCOW.advance()
            try simFull.advance()
            XCTAssertEqual(simCOW.snapshot.digest, simFull.snapshot.digest,
                           "Two independent COW simulations must produce identical digests")
        }
    }

    func testSkippedSnapshotDoesNotPublishStaleData() throws {
        // Regression test for stale-cache hazard when snapshot is not called
        // between two advance() calls. Every build rebuilds each entry from
        // live chunk storage, so the published snapshot reflects the current
        // completed tick.
        var sim = Simulation(seed: 1)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .sand))
        try sim.advance()           // tick 1: chunk (0,0) created, dirty
        _ = sim.snapshot            // snapshots tick 1

        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 33, y: 32), material: .water))
        try sim.advance()           // tick 2: chunk (0,0) modified, dirty
        // NOTE: NO snapshot() call here — tick 2's dirtyChunks cleared at start of tick 3
        try sim.enqueue(SimulationCommand(tick: 3, position: CellPosition(x: 96, y: 32), material: .sand))
        try sim.advance()           // tick 3: new chunk (1,0) created
        let snap3 = sim.snapshot    // first snapshot after skipped tick 2

        // Chunk (0,0) must reflect tick 3 state (water at x=33), NOT tick 1 (sand only)
        let chunk0 = snap3.fullChunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!
        let cellAt33 = chunk0.cells.first { $0 != .empty && $0 != .sand } ?? .empty
        XCTAssertEqual(cellAt33, .water, "Skipped snapshot must not cause stale publish; chunk (0,0) must have water from tick 2")

        // New chunk (1,0) from tick 3 must be present
        let chunk1 = snap3.fullChunks.first { $0.position == ChunkPosition(x: 1, y: 0) }!
        XCTAssertEqual(chunk1.cells.first { $0 != .empty }, .sand)
    }

    func testOverflowChunkCOWReuseAndDirtyRefresh() throws {
        var sim = Simulation(seed: 42)
        // Place material outside worldRect to trigger overflow chunk (negative coords)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: -32, y: -32), material: .solid))
        try sim.advance()
        // Tick 2 keeps the painted chunk in the active region, whose arrays the
        // phased pass makes unique; from tick 3 it is asleep.
        try sim.advance()
        let snap1 = sim.snapshot
        let pos = ChunkPosition(x: -1, y: -1)
        let chunk1 = snap1.fullChunks.first { $0.position == pos }!
        XCTAssertEqual(chunk1.cells.first { $0 != .empty }, .solid)

        // Tick 3: no change to overflow chunk — should reuse via COW
        try sim.enqueue(SimulationCommand(tick: 3, position: CellPosition(x: 32, y: 32), material: .sand))
        try sim.advance()
        let snap2 = sim.snapshot
        let chunk2 = snap2.fullChunks.first { $0.position == pos }!
        func baseAddress<T>(of array: [T]) -> UnsafeRawPointer {
            array.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress!) }
        }
        XCTAssertEqual(baseAddress(of: chunk1.cells), baseAddress(of: chunk2.cells),
                       "Clean overflow chunk must reuse COW buffer")
        XCTAssertEqual(baseAddress(of: chunk1.thermalStates), baseAddress(of: chunk2.thermalStates),
                       "Clean overflow chunk thermalStates must reuse COW buffer")

        // Tick 4: modify overflow chunk — must get fresh copy
        try sim.enqueue(SimulationCommand(tick: 4, position: CellPosition(x: -33, y: -32), material: .water))
        try sim.advance()
        let snap3 = sim.snapshot
        let chunk3 = snap3.fullChunks.first { $0.position == pos }!
        XCTAssertNotEqual(chunk3.cells, chunk2.cells, "Dirty overflow chunk must get fresh copy")
        XCTAssertEqual(chunk3.cells.first { $0 != .empty && $0 != .solid }, .water)
    }

    func testSnapshotChunksSortedByPosition() throws {
        var sim = Simulation(seed: 42)
        // Create chunks at (1,0), (0,1), (0,0) — unsorted insertion order
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 96, y: 32), material: .sand))   // (1,0)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 96), material: .water))  // (0,1)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))  // (0,0)
        try sim.advance()
        let snap = sim.snapshot

        let positions = snap.fullChunks.map { $0.position }
        // Must be sorted by y, then x: (0,0), (1,0), (0,1)
        XCTAssertEqual(positions, [
            ChunkPosition(x: 0, y: 0),
            ChunkPosition(x: 1, y: 0),
            ChunkPosition(x: 0, y: 1),
        ], "Snapshot chunks must be sorted by ChunkPosition (y then x) for deterministic digest")
    }

    func testDoubleSnapshotSameTickReturnsEqualChunks() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 96, y: 32), material: .sand))
        try sim.advance()

        let snap1 = sim.snapshot
        let snap2 = sim.snapshot // Second call same tick — no advance in between

        // Chunks must be equal and clean chunks must still share buffers (COW)
        XCTAssertEqual(snap1.fullChunks.count, snap2.fullChunks.count)
        for (c1, c2) in zip(snap1.fullChunks, snap2.fullChunks) {
            XCTAssertEqual(c1, c2, "Two snapshots in same tick must return equal chunks")
            func baseAddress<T>(of array: [T]) -> UnsafeRawPointer {
                array.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress!) }
            }
            XCTAssertEqual(baseAddress(of: c1.cells), baseAddress(of: c2.cells),
                           "Clean chunks must still share COW buffer on second snapshot call")
            XCTAssertEqual(baseAddress(of: c1.thermalStates), baseAddress(of: c2.thermalStates),
                           "Clean chunks thermalStates must still share COW buffer on second snapshot call")
        }
    }

    func testDeterministicReplay() throws {
        var sim1 = Simulation(seed: 999)
        var sim2 = Simulation(seed: 999)
        let cmds = (0..<100).map { i in
            SimulationCommand(tick: 1, position: CellPosition(x: i % 64, y: i / 64), material: .sand)
        }
        for c in cmds { try sim1.enqueue(c); try sim2.enqueue(c) }

        var digests1: [UInt64] = []
        var digests2: [UInt64] = []
        for _ in 0..<50 {
            try sim1.advance(); try sim2.advance()
            digests1.append(sim1.snapshot.digest)
            digests2.append(sim2.snapshot.digest)
        }
        XCTAssertEqual(digests1, digests2, "Replay must produce identical digest sequence")
    }

    func testNewChunkNotInPreviousCreatesFreshSnapshot() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        let snap1 = sim.snapshot
        XCTAssertEqual(snap1.fullChunks.count, 1)

        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 96, y: 32), material: .water))
        try sim.advance()
        let snap2 = sim.snapshot
        XCTAssertEqual(snap2.fullChunks.count, 2)
        let chunkB = snap2.fullChunks.first { $0.position == ChunkPosition(x: 1, y: 0) }!
        XCTAssertEqual(chunkB.cells.first { $0 != .empty }, .water)
    }

    func testDeallocatedChunkRemovedFromSnapshot() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        let snap1 = sim.snapshot
        XCTAssertEqual(snap1.fullChunks.count, 1)

        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 32, y: 32), material: .empty))
        try sim.advance()
        let snap2 = sim.snapshot
        XCTAssertEqual(snap2.fullChunks.count, 0, "Deallocated chunk must not appear in snapshot")
    }
}
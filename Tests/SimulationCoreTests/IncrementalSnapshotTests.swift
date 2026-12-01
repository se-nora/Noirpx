import XCTest
@testable import SimulationCore

final class IncrementalSnapshotTests: XCTestCase {

    func testDeallocatedChunkAppearsInRemoved() throws {
        var sim = Simulation(seed: 42)
        // Allocate chunk (0,0) with one solid cell
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        // Clear the cell back to empty -> occupiedCount reaches 0 -> chunk deallocated
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 32, y: 32), material: .empty))
        try sim.advance()

        // Read full snapshot first (populates COW cache), then incremental
        _ = sim.snapshot
        let inc = sim.incrementalSnapshot
        XCTAssertTrue(inc.removed.contains(ChunkPosition(x: 0, y: 0)),
            "Deallocated chunk (0,0) should be in removed set")
        XCTAssertFalse(inc.allKeys.contains(ChunkPosition(x: 0, y: 0)),
            "Deallocated chunk (0,0) should NOT be in allKeys")
    }

    func testDirtySortedByChunkYX() throws {
        var sim = Simulation(seed: 42)
        // Dirty chunks enqueued in scrambled (x, y) order
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 200, y: 200), material: .solid))  // chunk (3, 3)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))    // chunk (0, 0)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 100, y: 50), material: .solid))   // chunk (1, 0)
        try sim.advance()

        _ = sim.snapshot
        let inc = sim.incrementalSnapshot
        let positions = inc.dirty.map { $0.position }
        // Expected sorted by (chunkY, chunkX): (0,0), (1,0), (3,3)
        XCTAssertEqual(positions, [
            ChunkPosition(x: 0, y: 0),
            ChunkPosition(x: 1, y: 0),
            ChunkPosition(x: 3, y: 3)
        ])
    }

    func testAllKeysMatchesActiveChunks() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 200, y: 200), material: .solid))
        try sim.advance()

        _ = sim.snapshot
        let inc = sim.incrementalSnapshot
        var expected = Set<ChunkPosition>()
        for chunk in sim.snapshot.chunks.fullChunks {
            expected.insert(chunk.position)
        }
        XCTAssertEqual(inc.allKeys, expected,
            "allKeys should equal the set of all active chunk positions")
    }

    func testDigestUnchangedByIncrementalSnapshot() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.advance()
        let digestBefore = sim.snapshot.digest

        // Calling incrementalSnapshot must not alter the full snapshot's digest
        _ = sim.snapshot
        _ = sim.incrementalSnapshot
        let digestAfter = sim.snapshot.digest

        XCTAssertEqual(digestBefore, digestAfter,
            "Digest must be unchanged after building incremental snapshot")
    }

    func testDirtyRatioCaveRun() throws {
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        var totalDirty = 0
        var totalActiveChunks = 0
        for _ in 0..<1000 {
            // Viewport-sized active chunk region around character (matches worker behavior)
            let center = run.character.cameraCenter
            let chunkPos = SimulationGrid.locate(center).0
            let halfChunks = 4  // ~8 chunks each dimension = viewport size
            let activeChunks = ChunkRegion(
                x: (chunkPos.x - halfChunks)...(chunkPos.x + halfChunks),
                y: (chunkPos.y - halfChunks)...(chunkPos.y + halfChunks)
            )
            try run.advance(horizontal: 0, jump: false, activeChunks: activeChunks)
            // Read full snapshot first (non-mutating, leaves dirty set intact)
            _ = run.simulation.snapshot
            let inc = run.incrementalSnapshot
            totalDirty += inc.dirty.count
            totalActiveChunks += activeChunks.chunkCount
        }
        let ratio = Double(totalDirty) / Double(max(totalActiveChunks, 1))
        XCTAssertLessThanOrEqual(ratio, 0.10,
            "Dirty ratio \(ratio) should be ≤ 10% over 1000 ticks with viewport-limited processing")
    }

    func testDirtyRatioSandAvalanche() throws {
        var sim = Simulation(seed: 2)
        var totalDirty = 0
        var totalActiveChunks = 0
        // Active region around the sand drop position
        let center = CellPosition(x: 128, y: 64)
        let chunkPos = SimulationGrid.locate(center).0
        let halfChunks = 4
        let activeChunks = ChunkRegion(
            x: (chunkPos.x - halfChunks)...(chunkPos.x + halfChunks),
            y: (chunkPos.y - halfChunks)...(chunkPos.y + halfChunks)
        )
        for tick in 0..<1000 {
            if tick % 50 == 0 {
                // Periodic sand drop triggers avalanches across chunks
                try sim.enqueue(SimulationCommand(
                    tick: UInt64(tick + 1),
                    position: CellPosition(x: 128, y: 64),
                    material: .sand
                ))
            }
            try sim.advance(activeChunks: activeChunks)
            _ = sim.snapshot
            let inc = sim.incrementalSnapshot
            totalDirty += inc.dirty.count
            totalActiveChunks += activeChunks.chunkCount
        }
        let ratio = Double(totalDirty) / Double(max(totalActiveChunks, 1))
        XCTAssertLessThanOrEqual(ratio, 0.10,
            "Dirty ratio \(ratio) should be ≤ 10% over 1000 sand-avalanche ticks with viewport-limited processing")
    }

    func testIncrementalSnapshotDeterministicSequence() throws {
        var sim1 = Simulation(seed: 12345)
        var sim2 = Simulation(seed: 12345)

        for tick in 1...50 {
            try sim1.enqueue(SimulationCommand(
                tick: UInt64(tick),
                position: CellPosition(x: 10 + tick, y: 10),
                material: .sand
            ))
            try sim2.enqueue(SimulationCommand(
                tick: UInt64(tick),
                position: CellPosition(x: 10 + tick, y: 10),
                material: .sand
            ))

            try sim1.advance()
            try sim2.advance()

            _ = sim1.snapshot
            _ = sim2.snapshot

            let inc1 = sim1.incrementalSnapshot
            let inc2 = sim2.incrementalSnapshot

            XCTAssertEqual(inc1.dirty, inc2.dirty,
                "Tick \(tick): dirty chunks must be identical for same seed")
            XCTAssertEqual(inc1.removed, inc2.removed,
                "Tick \(tick): removed chunks must be identical for same seed")
            XCTAssertEqual(inc1.allKeys, inc2.allKeys,
                "Tick \(tick): allKeys must be identical for same seed")
        }
    }
}
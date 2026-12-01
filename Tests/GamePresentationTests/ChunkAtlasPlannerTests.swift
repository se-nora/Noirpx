import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class ChunkAtlasPlannerTests: XCTestCase {

    private func makeSnapshot(chunks: [ChunkSnapshot]) -> SimulationSnapshot {
        let positions = chunks.map { $0.position }
        let fullKeys = Set(positions)
        let incremental = SimulationSnapshot.IncrementalChunks(
            dirty: chunks,
            fullKeys: fullKeys,
            all: chunks
        )
        return SimulationSnapshot(
            tick: 0,
            seed: 0,
            randomState: 0,
            chunks: incremental,
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [],
            debris: [],
            rigidBodies: []
        )
    }

    private func makeChunk(pos: ChunkPosition, materials: [Material] = []) -> ChunkSnapshot {
        let w = Simulation.chunkWidth
        let h = Simulation.chunkWidth
        var cells = materials.isEmpty ? [Material](repeating: .empty, count: w * h) : materials
        if cells.count != w * h {
            cells = [Material](repeating: .empty, count: w * h)
        }
        let thermals = [ThermalCellState](repeating: ThermalCellState.zero, count: w * h)
        return ChunkSnapshot(position: pos, cells: cells, thermalStates: thermals)
    }

    func testPlanEmptyRemovedDirtyAllKeys() {
        // No removed, no dirty, empty allKeys -> evict all non-visible current keys, upload none
        let removed: Set<ChunkPosition> = []
        let dirty: [ChunkSnapshot] = []
        let allKeys: Set<ChunkPosition> = []
        let currentKeys: Set<ChunkPosition> = [ChunkPosition(x: 0, y: 0), ChunkPosition(x: 1, y: 1)]
        let visibleRegion = ChunkRegion(x: -1...1, y: -1...1)

        let plan = ChunkAtlasPlanner.plan(
            removed: removed,
            dirty: dirty,
            allKeys: allKeys,
            currentKeys: currentKeys,
            visibleRegion: visibleRegion
        )

        // Both current keys are visible -> retained as safety net; nothing evicted
        XCTAssertTrue(plan.evict.isEmpty, "Visible current keys are retained as safety net")
        XCTAssertTrue(plan.upload.isEmpty)
        XCTAssertEqual(plan.retain, Set(visibleRegion.positions))
    }

    func testPlanRetainsAllKeysAndVisible() {
        let removed: Set<ChunkPosition> = []
        let dirty: [ChunkSnapshot] = []
        let allKeys: Set<ChunkPosition> = [ChunkPosition(x: 0, y: 0), ChunkPosition(x: 5, y: 5)]
        let currentKeys: Set<ChunkPosition> = [ChunkPosition(x: 0, y: 0), ChunkPosition(x: 1, y: 1)]
        let visibleRegion = ChunkRegion(x: -1...1, y: -1...1)

        let plan = ChunkAtlasPlanner.plan(
            removed: removed,
            dirty: dirty,
            allKeys: allKeys,
            currentKeys: currentKeys,
            visibleRegion: visibleRegion
        )

        // Retain = allKeys ∪ visible
        let expectedRetain = allKeys.union(Set(visibleRegion.positions))
        XCTAssertEqual(plan.retain, expectedRetain)
        // Evict = currentKeys - retain; both current keys are retained
        // ((0,0) in allKeys, (1,1) in visibleRegion safety net) -> empty
        XCTAssertTrue(plan.evict.isEmpty)
    }

    func testPlanUploadsDirtyChunks() {
        let removed: Set<ChunkPosition> = []
        let dirtyChunk = makeChunk(pos: ChunkPosition(x: 2, y: 2))
        let dirty = [dirtyChunk]
        let allKeys: Set<ChunkPosition> = [ChunkPosition(x: 2, y: 2)]
        let currentKeys: Set<ChunkPosition> = []
        let visibleRegion = ChunkRegion(x: 0...3, y: 0...3)

        let plan = ChunkAtlasPlanner.plan(
            removed: removed,
            dirty: dirty,
            allKeys: allKeys,
            currentKeys: currentKeys,
            visibleRegion: visibleRegion
        )

        XCTAssertEqual(plan.upload.count, 1)
        XCTAssertEqual(plan.upload[0].position, ChunkPosition(x: 2, y: 2))
    }

    func testPlanEvictsRemoved() {
        let removed: Set<ChunkPosition> = [ChunkPosition(x: 0, y: 0)]
        let dirty: [ChunkSnapshot] = []
        let allKeys: Set<ChunkPosition> = [ChunkPosition(x: 1, y: 1)]
        let currentKeys: Set<ChunkPosition> = [ChunkPosition(x: 0, y: 0), ChunkPosition(x: 1, y: 1)]
        let visibleRegion = ChunkRegion(x: 0...1, y: 0...1)

        let plan = ChunkAtlasPlanner.plan(
            removed: removed,
            dirty: dirty,
            allKeys: allKeys,
            currentKeys: currentKeys,
            visibleRegion: visibleRegion
        )

        XCTAssertTrue(plan.evict.contains(ChunkPosition(x: 0, y: 0)))
        XCTAssertFalse(plan.evict.contains(ChunkPosition(x: 1, y: 1)))
    }

    func testPlanVisibleSafetyNet() {
        // Chunk is visible but not in allKeys -> kept in retain
        let removed: Set<ChunkPosition> = []
        let dirty: [ChunkSnapshot] = []
        let allKeys: Set<ChunkPosition> = []
        let currentKeys: Set<ChunkPosition> = [ChunkPosition(x: 0, y: 0)]
        let visibleRegion = ChunkRegion(x: 0...0, y: 0...0) // contains (0,0)

        let plan = ChunkAtlasPlanner.plan(
            removed: removed,
            dirty: dirty,
            allKeys: allKeys,
            currentKeys: currentKeys,
            visibleRegion: visibleRegion
        )

        // Visible acts as safety net: (0,0) is retained even though not in allKeys
        XCTAssertTrue(plan.retain.contains(ChunkPosition(x: 0, y: 0)))
        XCTAssertTrue(plan.evict.isEmpty)
    }

    func testPlanAllKeysOutsideVisibleStillRetained() {
        // allKeys chunk outside visible region should still be retained
        let removed: Set<ChunkPosition> = []
        let dirty: [ChunkSnapshot] = []
        let allKeys: Set<ChunkPosition> = [ChunkPosition(x: 10, y: 10)]
        let currentKeys: Set<ChunkPosition> = [ChunkPosition(x: 10, y: 10)]
        let visibleRegion = ChunkRegion(x: 0...1, y: 0...1)

        let plan = ChunkAtlasPlanner.plan(
            removed: removed,
            dirty: dirty,
            allKeys: allKeys,
            currentKeys: currentKeys,
            visibleRegion: visibleRegion
        )

        XCTAssertTrue(plan.retain.contains(ChunkPosition(x: 10, y: 10)))
        XCTAssertTrue(plan.evict.isEmpty)
    }
}
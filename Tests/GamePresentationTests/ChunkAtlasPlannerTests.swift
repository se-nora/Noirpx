import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class ChunkAtlasPlannerTests: XCTestCase {

    private func makeSnapshot(chunks: [ChunkSnapshot]) -> SimulationSnapshot {
        SimulationSnapshot(
            tick: 0,
            seed: 0,
            randomState: 0,
            chunks: chunks,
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

    // MARK: - Residency mask (streamed world)

    private func chunk(_ x: Int, _ y: Int) -> ChunkPosition { ChunkPosition(x: x, y: y) }

    func testStreamedEvictsRemovedEvenWhenVisible() {
        let a = chunk(3, -5)
        let b = chunk(4, -5)
        let plan = ChunkAtlasPlanner.plan(
            removed: [a],
            dirty: [],
            allKeys: [a, b],
            currentKeys: [a, b],
            visibleRegion: ChunkRegion(x: 2...5, y: -6 ... -4),
            residentChunks: [a, b]
        )
        XCTAssertTrue(plan.evict.contains(a))
        XCTAssertFalse(plan.retain.contains(a))
        XCTAssertTrue(plan.retain.contains(b))
        XCTAssertFalse(plan.evict.contains(b))
    }

    func testStreamedEvictsChunkAbsentFromAllKeysInsideVisible() {
        // Lost from allKeys without a `removed` entry (skipped bundle): the
        // visible safety net must not keep it with a mask.
        let gone = chunk(3, -5)
        let kept = chunk(4, -5)
        let plan = ChunkAtlasPlanner.plan(
            removed: [],
            dirty: [],
            allKeys: [kept],
            currentKeys: [gone, kept],
            visibleRegion: ChunkRegion(x: 2...5, y: -6 ... -4),
            residentChunks: [gone, kept]
        )
        XCTAssertTrue(plan.evict.contains(gone))
        XCTAssertFalse(plan.retain.contains(gone))
        XCTAssertEqual(plan.retain, [kept])
    }

    func testStreamedEvictsChunkAbsentFromMaskButPresentInAllKeys() {
        let lostFromMask = chunk(3, -5)
        let kept = chunk(4, -5)
        let plan = ChunkAtlasPlanner.plan(
            removed: [],
            dirty: [makeChunk(pos: lostFromMask), makeChunk(pos: kept)],
            allKeys: [lostFromMask, kept],
            currentKeys: [lostFromMask, kept],
            visibleRegion: ChunkRegion(x: 2...5, y: -6 ... -4),
            residentChunks: [kept]
        )
        XCTAssertTrue(plan.evict.contains(lostFromMask))
        XCTAssertFalse(plan.retain.contains(lostFromMask))
        XCTAssertEqual(plan.retain, [kept])
        XCTAssertEqual(plan.upload.map(\.position), [kept])
        XCTAssertTrue(plan.unloaded.contains(lostFromMask))
        XCTAssertFalse(plan.unloaded.contains(kept))
    }

    func testStreamedNeverUploadsChunkOutsideAllKeys() {
        let held = chunk(3, -5)
        let stray = chunk(4, -5)
        let plan = ChunkAtlasPlanner.plan(
            removed: [],
            dirty: [makeChunk(pos: held), makeChunk(pos: stray)],
            allKeys: [held],
            currentKeys: [],
            visibleRegion: ChunkRegion(x: 2...5, y: -6 ... -4),
            residentChunks: [held, stray]
        )
        XCTAssertEqual(plan.upload.map(\.position), [held])
        XCTAssertFalse(plan.retain.contains(stray))
    }

    func testStreamedUnloadedIsVisibleMinusMask() {
        let region = ChunkRegion(x: 2...4, y: -6 ... -5)
        let mask: Set<ChunkPosition> = [chunk(2, -6), chunk(3, -5), chunk(9, -9)]
        let plan = ChunkAtlasPlanner.plan(
            removed: [],
            dirty: [],
            allKeys: [chunk(2, -6)],
            currentKeys: [],
            visibleRegion: region,
            residentChunks: mask
        )
        XCTAssertEqual(plan.unloaded, Set(region.positions).subtracting(mask))
        XCTAssertEqual(plan.unloaded.count, 4)
        // Resident but empty (in mask, not in allKeys): neither unloaded nor retained.
        XCTAssertFalse(plan.unloaded.contains(chunk(3, -5)))
        XCTAssertFalse(plan.retain.contains(chunk(3, -5)))
    }

    func testNilMaskMatchesExistingPlan() {
        let removed: Set<ChunkPosition> = [chunk(0, 0)]
        let dirty = [makeChunk(pos: chunk(1, 1))]
        let allKeys: Set<ChunkPosition> = [chunk(1, 1), chunk(10, 10)]
        let currentKeys: Set<ChunkPosition> = [chunk(0, 0), chunk(1, 1), chunk(7, 7)]
        let region = ChunkRegion(x: 0...2, y: 0...2)

        let implicit = ChunkAtlasPlanner.plan(
            removed: removed, dirty: dirty, allKeys: allKeys,
            currentKeys: currentKeys, visibleRegion: region)
        let explicit = ChunkAtlasPlanner.plan(
            removed: removed, dirty: dirty, allKeys: allKeys,
            currentKeys: currentKeys, visibleRegion: region, residentChunks: nil)

        let expectedRetain = allKeys.union(Set(region.positions))
        for plan in [implicit, explicit] {
            XCTAssertEqual(plan.retain, expectedRetain)
            XCTAssertEqual(plan.evict, removed.union(currentKeys.subtracting(expectedRetain)))
            XCTAssertEqual(plan.upload.map(\.position), [chunk(1, 1)])
            XCTAssertTrue(plan.unloaded.isEmpty)
        }
    }
}
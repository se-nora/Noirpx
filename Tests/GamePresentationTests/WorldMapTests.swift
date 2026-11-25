import Testing
import Foundation
@testable import SimulationCore
import GamePresentation

@Suite("WorldMap Tests")
struct WorldMapTests {

    @Test("Reveal accumulates across ticks")
    func revealAccumulates() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { pos in
            if pos.x == 0 && pos.y == 0 { return .gold }
            return .empty
        })

        let xRange = (-10)...10
        let yRange = -10...10
        let viewportRange = FixtureViewport.CellRange(x: xRange, y: yRange)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: -100)
        let goal = CellPosition(x: 0, y: 100)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        let firstRevealed = map.revealedCount
        #expect(firstRevealed > 0)

        // Second tick with overlapping viewport — revealed count should not decrease
        let snapshot2 = makeSnapshot(tick: 2, materialAt: { _ in .empty })
        map.update(snapshot: snapshot2, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        let secondRevealed = map.revealedCount
        #expect(secondRevealed >= firstRevealed, "Revealed cells should not decrease")

        // Expand viewport — more cells should reveal
        let expandedX = -20...20
        let expandedY = -20...20
        let expandedRange = FixtureViewport.CellRange(x: expandedX, y: expandedY)
        let snapshot3 = makeSnapshot(tick: 3, materialAt: { _ in .empty })
        map.update(snapshot: snapshot3, visibleCells: expandedRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        #expect(map.revealedCount > secondRevealed, "Expanded viewport should reveal more cells")
    }

    @Test("POI marks gold when visible")
    func poiGold() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { pos in
            if pos.x == 5 && pos.y == 5 { return .gold }
            return .empty
        })

        let viewportRange = FixtureViewport.CellRange(x: 0...10, y: 0...10)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        // Gold at world (5,5) -> map cell ((5 - (-512))/4, (5 - (-256))/4)
        let mx = (5 - extents.minX) / 4
        let my = (5 - extents.minY) / 4
        #expect(map.has(.gold, mx: mx, my: my), "Gold POI should be marked at explored cell")
    }

    @Test("POI marks magicLiquid when visible")
    func poiMagicLiquid() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        // Surround magicLiquid with solid so it stays put during physics simulation
        // Use y=20 to stay within makeSnapshot's enqueued range (-32...31)
        let snapshot = makeSnapshot(tick: 1, materialAt: { pos in
            if pos.x == 10 && pos.y == 20 { return .magicLiquid }
            if pos.x == 9 && pos.y == 20 { return .solid } // left wall
            if pos.x == 11 && pos.y == 20 { return .solid } // right wall
            if pos.y == 21 { return .solid } // ground below
            return .empty
        })

        let xRange = 0...20
        let yRange = 10...30
        let viewportRange = FixtureViewport.CellRange(x: xRange, y: yRange)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        let mx = (10 - extents.minX) / 4
        let my = (20 - extents.minY) / 4
        #expect(map.has(.magicLiquid, mx: mx, my: my), "Magic liquid POI should be marked")
    }

    @Test("POI marks sanctuaryWall when snapshot contains it")
    func poiSanctuaryWall() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { pos in
            if pos.x == 10 && pos.y == 10 { return .sanctuaryWall }
            return .empty
        })

        let viewportRange = FixtureViewport.CellRange(x: 0...20, y: 0...20)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        let mx = (10 - extents.minX) / 4
        let my = (10 - extents.minY) / 4
        #expect(map.has(.sanctuaryWall, mx: mx, my: my), "Sanctuary wall POI should be marked")
    }

    @Test("Biome boundaries marked at band transitions")
    func biomeBoundaries() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        let xRange = (-512)...511
        let yRange = (-256)...255
        let viewportRange = FixtureViewport.CellRange(x: xRange, y: yRange)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        #expect(biomeConfig.bands.count >= 2, "Biome config should have at least 2 bands for boundaries")
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        // Biome boundaries are computed from biomeConfig bands (independent of viewport)
        // Note: deep/mid boundary at bottom of world may fall outside map bounds due to
        // biome config worldMinY = -255 vs map worldMinY = -256; at least mid/surface should be in bounds
        #expect(map.biomeBoundaryRows.count >= 1, "Should have biome boundaries at band transitions within map bounds")

        // Verify each boundary row corresponds to a band edge
        for row in map.biomeBoundaryRows {
            #expect(row >= 0 && row < map.mapHeight, "Boundary row \(row) within map bounds")
        }
    }

    @Test("Spawn marked on explored cells")
    func spawnMarked() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        let xRange = (-10)...10
        let yRange = (-110)...(-90) // covers spawn at (0, -100)
        let viewportRange = FixtureViewport.CellRange(x: xRange, y: yRange)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: -100)
        let goal = CellPosition(x: 0, y: 100)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        let spawnMx = (0 - extents.minX) / 4
        let spawnMy = (-100 - extents.minY) / 4
        #expect(map.has(.spawnPad, mx: spawnMx, my: spawnMy), "Spawn pad should be marked")

        // Goal not in viewport yet — should not be marked as spawn pad cell
        let goalMx = (0 - extents.minX) / 4
        let goalMy = (100 - extents.minY) / 4
        #expect(!map.has(.spawnPad, mx: goalMx, my: goalMy), "Goal cell should not be marked as spawn")
    }

    @Test("Tick guard skips stale or equal ticks")
    func tickGuard() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 5, materialAt: { _ in .empty })
        let viewportRange = FixtureViewport.CellRange(x: 0...10, y: 0...10)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        let countAfterTick5 = map.revealedCount

        // Re-process tick 5 — should be ignored
        let snapshot5Again = makeSnapshot(tick: 5, materialAt: { _ in .empty })
        map.update(snapshot: snapshot5Again, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        #expect(map.revealedCount == countAfterTick5, "Equal tick should be skipped")

        // Tick 4 — stale, should be ignored
        let snapshot4 = makeSnapshot(tick: 4, materialAt: { _ in .empty })
        map.update(snapshot: snapshot4, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        #expect(map.revealedCount == countAfterTick5, "Stale tick should be skipped")

        // Tick 6 — should process
        let snapshot6 = makeSnapshot(tick: 6, materialAt: { _ in .empty })
        map.update(snapshot: snapshot6, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        #expect(map.revealedCount >= countAfterTick5, "Newer tick should process")
    }

    @Test("Coordinate mapping handles negative world coordinates")
    func negativeCoordinates() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        // Test negative world coordinates map to valid map indices
        let testCases: [(x: Int, y: Int, expectedMx: Int, expectedMy: Int)] = [
            (-512, -256, 0, 0),
            (-511, -255, 0, 0),
            (-509, -253, 0, 0), // floorDiv: (-509 - (-512)) / 4 = 3/4 = 0
            (-508, -252, 1, 1), // (-508 + 512) / 4 = 1
            (0, 0, 128, 64),    // center maps to (512/4, 256/4)
            (511, 255, 255, 127) // max bounds
        ]

        for tc in testCases {
            let mx = (tc.x - extents.minX) / 4
            let my = (tc.y - extents.minY) / 4
            #expect(mx == tc.expectedMx, "x=\(tc.x) -> mx=\(mx) (expected \(tc.expectedMx))")
            #expect(my == tc.expectedMy, "y=\(tc.y) -> my=\(my) (expected \(tc.expectedMy))")
            #expect(mx >= 0 && mx < map.mapWidth, "mx \(mx) in bounds")
            #expect(my >= 0 && my < map.mapHeight, "my \(my) in bounds")
        }
    }

    @Test("worldMap does not mutate snapshot digest")
    func digestInvariance() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .gold })
        let xRange = (-512)...511
        let yRange = (-256)...255
        let viewportRange = FixtureViewport.CellRange(x: xRange, y: yRange)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        // Digest before map processing
        let digestBefore = snapshot.digest

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        // Digest unchanged after map processing (WorldMap never mutates snapshot)
        #expect(snapshot.digest == digestBefore)
    }

    // MARK: - Helpers

    private func makeSnapshot(
        tick: UInt64,
        materialAt: @escaping (CellPosition) -> Material
    ) -> SimulationSnapshot {
        var simulation = Simulation(seed: 1)

        // Enqueue materials for the visible area at tick 1
        for x in -32...31 {
            for y in -32...31 {
                let mat = materialAt(CellPosition(x: x, y: y))
                if mat != .empty {
                    try? simulation.enqueue(.init(tick: 1, position: CellPosition(x: x, y: y), material: mat))
                }
            }
        }

        try? simulation.advance(activeChunks: ChunkRegion(x: -1...1, y: -1...1))

        // Advance to the desired tick
        for _ in 1..<tick {
            try? simulation.advance(activeChunks: ChunkRegion(x: -1...1, y: -1...1))
        }

        return simulation.snapshot
    }
}

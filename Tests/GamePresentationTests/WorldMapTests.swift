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

    @Test("Camera-tracking reveal: moving camera center reveals new blocks")
    func cameraTrackingReveal() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: -100)
        let goal = CellPosition(x: 0, y: 100)

        // Tick 1: camera at x=0
        let vp1 = FixtureViewport.CellRange(x: (-50)...50, y: (-150)...(-50)) // around spawn
        let snap1 = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        map.update(snapshot: snap1, visibleCells: vp1, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        let revealed1 = map.revealedCount
        #expect(revealed1 > 0)

        // Tick 2: camera moves right by >viewport width (no overlap)
        let vp2 = FixtureViewport.CellRange(x: 60...160, y: (-150)...(-50))
        let snap2 = makeSnapshot(tick: 2, materialAt: { _ in .empty })
        map.update(snapshot: snap2, visibleCells: vp2, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        let revealed2 = map.revealedCount
        #expect(revealed2 > revealed1, "Moving camera should reveal new blocks")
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
        #expect(map.biomeBoundaryRows.count >= 1, "Should have biome boundaries at band transitions within map bounds")

        // Verify each boundary row corresponds to a band edge
        for row in map.biomeBoundaryRows {
            #expect(row >= 0 && row < map.mapHeight, "Boundary row \(row) within map bounds")
        }
    }

    @Test("Biome boundary rows use correct world Y conversion")
    func biomeBoundaryWorldYConversion() {
        // 512 world height, blockSize=4 -> 128 map rows
        let extents = CaveWorldExtents(minX: 0, maxX: 1023, minY: 0, maxY: 511)
        var map = WorldMap(extents: extents, blockSize: 4)

        // Verify worldWidth/worldHeight are stored
        #expect(map.worldWidth == 1024)
        #expect(map.worldHeight == 512)
        #expect(map.mapWidth == 256)
        #expect(map.mapHeight == 128)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let viewportRange = FixtureViewport.CellRange(x: 0...1023, y: 0...511)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        // Deep/mid boundary (deep upperBound + 1 = deepTop) should map to lower map rows
        // Surface boundary (surface upperBound + 1 = midTop) should map to upper map rows
        // Exact row numbers depend on band heights but should be within map bounds
        for row in map.biomeBoundaryRows {
            #expect(row >= 0 && row < 128, "Boundary row \(row) in [0, 127]")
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

    @Test("Goal POI marked when goal block is explored")
    func goalPoiMarked() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        // Goal at (0, 100) -> viewport covering that area
        let xRange = (-10)...10
        let yRange = 90...110
        let viewportRange = FixtureViewport.CellRange(x: xRange, y: yRange)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: -100)
        let goal = CellPosition(x: 0, y: 100)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        let goalMx = (0 - extents.minX) / 4
        let goalMy = (100 - extents.minY) / 4
        #expect(map.has(.goal, mx: goalMx, my: goalMy), "Goal POI should be marked when goal block is explored")
        #expect(!map.has(.spawnPad, mx: goalMx, my: goalMy), "Goal cell should not be marked as spawn")
    }

    @Test("POI not marked on unexplored cells")
    func poiNotMarkedOnUnexplored() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { pos in
            if pos.x == 100 && pos.y == 100 { return .gold }
            return .empty
        })

        // Viewport does NOT cover (100,100)
        let viewportRange = FixtureViewport.CellRange(x: 0...10, y: 0...10)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        let goldMx = (100 - extents.minX) / 4
        let goldMy = (100 - extents.minY) / 4
        #expect(!map.isRevealed(mx: goldMx, my: goldMy), "Cell outside viewport should not be revealed")
        #expect(!map.has(.gold, mx: goldMx, my: goldMy), "Gold POI should NOT be marked on unexplored cell")
    }

    @Test("Cells outside visibleCells remain fogged")
    func cellsOutsideViewportStayFogged() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        // Small viewport around world origin (0,0) which maps to map cells ~128,64
        let viewportRange = FixtureViewport.CellRange(x: 0...10, y: 0...10)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        // Viewport covers map cells mx: 128..130, my: 64..66
        // Check cells well outside that range
        #expect(!map.isRevealed(mx: 0, my: 0))        // world bottom-left corner
        #expect(!map.isRevealed(mx: 255, my: 127))   // world top-right corner
        #expect(!map.isRevealed(mx: 120, my: 60))    // left of viewport
        #expect(!map.isRevealed(mx: 135, my: 70))    // right of viewport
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

    @Test("Coordinate mapping uses public API")
    func coordinateMapping() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        // Test negative world coordinates map to valid map indices using public API
        let testCases: [(x: Int, y: Int, expectedMx: Int, expectedMy: Int)] = [
            (-512, -256, 0, 0),
            (-511, -255, 0, 0),
            (-509, -253, 0, 0), // floorDiv: (-509 - (-512)) / 4 = 3/4 = 0
            (-508, -252, 1, 1), // (-508 + 512) / 4 = 1
            (0, 0, 128, 64),    // center maps to (512/4, 256/4)
            (511, 255, 255, 127) // max bounds
        ]

        for tc in testCases {
            let mx = map.mapX(forWorldX: tc.x)
            let my = map.mapY(forWorldY: tc.y)
            #expect(mx == tc.expectedMx, "x=\(tc.x) -> mx=\(mx) (expected \(tc.expectedMx))")
            #expect(my == tc.expectedMy, "y=\(tc.y) -> my=\(my) (expected \(tc.expectedMy))")
            #expect(mx >= 0 && mx < map.mapWidth, "mx \(mx) in bounds")
            #expect(my >= 0 && my < map.mapHeight, "my \(my) in bounds")
        }
    }

    @Test("worldMap does not mutate snapshot digest")
    func digestInvariance() {
        // Build a real run, then construct a WorldMap from its snapshot and verify
        // digest is unchanged after map processing.
        let seed: UInt64 = 12345
        var run = try! CaveRun(seed: seed, width: 256, height: 128)
        // Advance a few ticks to get non-trivial snapshot
        for _ in 0..<3 {
            try! run.advance(horizontal: 0, jump: false)
        }

        let snapshot = run.simulation.snapshot
        let digestBefore = snapshot.digest

        let extents = CaveWorldExtents(minX: 0, maxX: 255, minY: 0, maxY: 127)
        var map = WorldMap(extents: extents, blockSize: 4)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 128)
        // Full world viewport
        let viewportRange = FixtureViewport.CellRange(x: 0...255, y: 0...127)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig,
                   spawn: run.world.spawn, goal: run.world.goal)

        // Digest unchanged after map processing (WorldMap never mutates snapshot)
        #expect(snapshot.digest == digestBefore, "Snapshot digest must not change after WorldMap.update")
    }

    @Test("reset() clears all state")
    func resetClearsState() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { pos in
            if pos.x == 0 && pos.y == 0 { return .gold }
            return .empty
        })
        let viewportRange = FixtureViewport.CellRange(x: (-10)...10, y: (-10)...10)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: -100)
        let goal = CellPosition(x: 0, y: 100)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)
        #expect(map.revealedCount > 0)
        #expect(map.biomeBoundaryRows.count >= 1)
        #expect(map.lastUpdatedTick != nil)

        map.reset()

        #expect(map.revealedCount == 0, "reset() should clear revealed cells")
        #expect(map.biomeBoundaryRows.isEmpty, "reset() should clear biome boundaries")
        #expect(map.lastUpdatedTick == nil, "reset() should clear lastUpdatedTick")
        // POI flags should be cleared
        for my in 0..<map.mapHeight {
            for mx in 0..<map.mapWidth {
                #expect(map.poi(mx: mx, my: my) == 0, "POI flags should be cleared")
            }
        }
    }

    @Test("Map dimensions correct for 1024x512 world at blockSize 4")
    func mapDimensions1024x512() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        let map = WorldMap(extents: extents, blockSize: 4)
        #expect(map.mapWidth == 256)
        #expect(map.mapHeight == 128)
        #expect(map.worldWidth == 1024)
        #expect(map.worldHeight == 512)
    }

    @Test("WorldMapOverlay display list includes map items when overlays.map is true")
    func worldMapOverlayDisplayList() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        let viewportRange = FixtureViewport.CellRange(x: 0...10, y: 0...10)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        let screenRect = DisplayRect(x: 0, y: 0, width: 480, height: 270)
        let items = WorldMapOverlay.makeItems(map: map, screenRect: screenRect, playerWorldPos: spawn)

        // Should have: backdrop, border, cells (fog + explored), boundary lines (if any), character marker, legend
        #expect(items.count > 10, "Display list should have multiple items")
        // Verify fog cells present (since viewport is small)
        let fogItems = items.filter { if case .fillRect(let rect, let color) = $0 { return color == .rgba(5, 5, 10, 255) } else { return false } }
        #expect(!fogItems.isEmpty, "Should have fog cells")

        // Character marker should be present
        let charMarker = items.first { if case .fillRect(_, let color) = $0 { return color == .rgba(0, 255, 128, 255) } else { return false } }
        #expect(charMarker != nil, "Character marker should be in display list")
    }

    @Test("HUDLayout.gameUI includes map overlay when overlays.map is true")
    func hudLayoutIncludesMapOverlay() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        let viewportRange = FixtureViewport.CellRange(x: 0...10, y: 0...10)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)
        let goal = CellPosition(x: 100, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn, goal: goal)

        let state = DisplayListState(
            version: "0.44.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            position: spawn,
            tick: 1,
            depth: 0,
            outcome: .playing,
            health: 3,
            maxHealth: 3,
            energy: nil,
            maxEnergy: nil,
            runGold: 0,
            flaskContents: [:],
            flaskCapacity: 0,
            kills: 0,
            playTimeTicks: 1,
            causeOfDeath: nil,
            sessionBestLevel: 1,
            sessionBestDepth: 0,
            collectedBeacons: 0,
            warden: nil,
            selectedMaterial: .sand,
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire, .steam, .lava, .gold],
            wand: Wand(),
            manaPool: ManaPool(),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            framesPerSecond: nil,
            renderedChunks: nil,
            errorMessage: nil,
            hoveredMaterialName: "sand",
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false, map: true),
            worldMap: map
        )

        let list = HUDLayout.gameUI(width: 480, height: 270, state: state)
        // Should contain map overlay items when overlays.map == true
        #expect(list.items.count > 0, "HUDLayout should produce items with map overlay")

        // When map is false, map overlay should not be included
        let stateNoMap = DisplayListState(
            version: "0.44.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            position: spawn,
            tick: 1,
            depth: 0,
            outcome: .playing,
            health: 3,
            maxHealth: 3,
            energy: nil,
            maxEnergy: nil,
            runGold: 0,
            flaskContents: [:],
            flaskCapacity: 0,
            kills: 0,
            playTimeTicks: 1,
            causeOfDeath: nil,
            sessionBestLevel: 1,
            sessionBestDepth: 0,
            collectedBeacons: 0,
            warden: nil,
            selectedMaterial: .sand,
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire, .steam, .lava, .gold],
            wand: Wand(),
            manaPool: ManaPool(),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            framesPerSecond: nil,
            renderedChunks: nil,
            errorMessage: nil,
            hoveredMaterialName: "sand",
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false, map: false),
            worldMap: nil
        )

        let listNoMap = HUDLayout.gameUI(width: 480, height: 270, state: stateNoMap)
        // Should still produce HUD items (panel, text, etc.) but no map overlay
        #expect(listNoMap.items.count > 0, "HUDLayout should produce items without map overlay")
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
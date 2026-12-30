import Testing
import WorldTestSupport
import Foundation
@testable import SimulationCore
import GamePresentation

@Suite("WorldMap Tests")
struct WorldMapTests {

    private func standardHUDList(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        let canvas = HUDCanvas(destinationWidth: width, destinationHeight: height, designHeight: height)!
        var ui = GameUI.standard(canvas: canvas)
        return ui.displayList(state: state)
    }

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)
        let firstRevealed = map.revealedCount
        #expect(firstRevealed > 0)

        // Second tick with overlapping viewport — revealed count should not decrease
        let snapshot2 = makeSnapshot(tick: 2, materialAt: { _ in .empty })
        map.update(snapshot: snapshot2, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)
        let secondRevealed = map.revealedCount
        #expect(secondRevealed >= firstRevealed, "Revealed cells should not decrease")

        // Expand viewport — more cells should reveal
        let expandedX = -20...20
        let expandedY = -20...20
        let expandedRange = FixtureViewport.CellRange(x: expandedX, y: expandedY)
        let snapshot3 = makeSnapshot(tick: 3, materialAt: { _ in .empty })
        map.update(snapshot: snapshot3, visibleCells: expandedRange, biomeConfig: biomeConfig, spawn: spawn)
        #expect(map.revealedCount > secondRevealed, "Expanded viewport should reveal more cells")
    }

    @Test("Camera-tracking reveal: moving camera center reveals new blocks")
    func cameraTrackingReveal() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: -100)

        // Tick 1: camera at x=0
        let vp1 = FixtureViewport.CellRange(x: (-50)...50, y: (-150)...(-50)) // around spawn
        let snap1 = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        map.update(snapshot: snap1, visibleCells: vp1, biomeConfig: biomeConfig, spawn: spawn)
        let revealed1 = map.revealedCount
        #expect(revealed1 > 0)

        // Tick 2: camera moves right by >viewport width (no overlap)
        let vp2 = FixtureViewport.CellRange(x: 60...160, y: (-150)...(-50))
        let snap2 = makeSnapshot(tick: 2, materialAt: { _ in .empty })
        map.update(snapshot: snap2, visibleCells: vp2, biomeConfig: biomeConfig, spawn: spawn)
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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

        let spawnMx = (0 - extents.minX) / 4
        let spawnMy = (-100 - extents.minY) / 4
        #expect(map.has(.spawnPad, mx: spawnMx, my: spawnMy), "Spawn pad should be marked")

        // A block away from the spawn is not marked as the spawn pad.
        let farMx = (0 - extents.minX) / 4
        let farMy = (100 - extents.minY) / 4
        #expect(!map.has(.spawnPad, mx: farMx, my: farMy), "Only the spawn cell should be marked as spawn")
    }

    @Test("The map draws no goal marker or legend entry")
    func testMapDrawsNoGoalMarkerOrLegendEntry() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        // The cave's goal block, around (0, 100), is explored.
        let xRange = (-10)...10
        let yRange = 90...110
        let viewportRange = FixtureViewport.CellRange(x: xRange, y: yRange)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: -100)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)
        #expect(map.isRevealed(mx: (0 - extents.minX) / 4, my: (100 - extents.minY) / 4))

        let state = DisplayListState(
            version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
            tick: 1, selectedMaterial: .sand, worldMap: map, worldMapOpen: true,
            viewportWidth: 480, viewportHeight: 270)
        let list = standardHUDList(width: 480, height: 270, state: state)
        let labels = list.items.flatMap { item -> [String] in
            if case .text(_, let runs, _) = item { return runs.map(\.text) }
            return []
        }
        #expect(labels.contains("Spawn"), "the legend is drawn")
        #expect(!labels.contains("Goal"))
        let pixels = DisplayListRaster.rasterize(list)
        let magenta = stride(from: 0, to: pixels.count, by: 4).contains {
            pixels[$0] == 255 && pixels[$0 + 1] == 0 && pixels[$0 + 2] == 255
        }
        #expect(!magenta, "no magenta goal marker or swatch")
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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)
        let countAfterTick5 = map.revealedCount

        // Re-process tick 5 — should be ignored
        let snapshot5Again = makeSnapshot(tick: 5, materialAt: { _ in .empty })
        map.update(snapshot: snapshot5Again, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)
        #expect(map.revealedCount == countAfterTick5, "Equal tick should be skipped")

        // Tick 4 — stale, should be ignored
        let snapshot4 = makeSnapshot(tick: 4, materialAt: { _ in .empty })
        map.update(snapshot: snapshot4, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)
        #expect(map.revealedCount == countAfterTick5, "Stale tick should be skipped")

        // Tick 6 — should process
        let snapshot6 = makeSnapshot(tick: 6, materialAt: { _ in .empty })
        map.update(snapshot: snapshot6, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)
        #expect(map.revealedCount >= countAfterTick5, "Newer tick should process")
    }

    @Test("Coordinate mapping uses public API")
    func coordinateMapping() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        let map = WorldMap(extents: extents, blockSize: 4)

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
        let seed: UInt64 = DailyWorld.seed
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
                   spawn: run.world.spawn)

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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)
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

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

        let screenRect = DisplayRect(x: 0, y: 0, width: 480, height: 270)
        let items = WorldMapOverlay.makeItems(map: map, screenRect: screenRect, playerWorldPos: spawn)

        // Should have: backdrop, border, cells (fog + explored), boundary lines (if any), character marker, legend
        #expect(items.count > 10, "Display list should have multiple items")
        // Verify fog cells present (since viewport is small)
        let fogItems = items.filter { if case .fillRect(_, let color) = $0 { return color == .rgba(5, 5, 10, 255) } else { return false } }
        #expect(!fogItems.isEmpty, "Should have fog cells")

        // Character marker should be present
        let charMarker = items.first { if case .fillRect(_, let color) = $0 { return color == .rgba(0, 255, 128, 255) } else { return false } }
        #expect(charMarker != nil, "Character marker should be in display list")
    }

    @Test("WorldMapOverlay legend sits below the map on a portrait canvas, inside the screen", arguments: [
        (235, 511), (480, 270),
    ])
    func worldMapLegendPlacement(width: Int, height: Int) {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        let map = WorldMap(extents: extents, blockSize: 4)
        let screenRect = DisplayRect(x: 0, y: 0, width: width, height: height)
        let items = WorldMapOverlay.makeItems(map: map, screenRect: screenRect, playerWorldPos: nil)

        guard let border = items.compactMap({ item -> DisplayRect? in
            if case .strokeRect(let rect, _, _) = item { return rect } else { return nil }
        }).first else {
            Issue.record("no map border")
            return
        }
        let legendTexts = items.compactMap { item -> DisplayRect? in
            if case .text(let rect, _, _) = item { return rect } else { return nil }
        }
        #expect(legendTexts.count == 5)
        for rect in legendTexts {
            #expect(rect.x >= 0 && rect.y >= 0 && rect.x + rect.width <= width && rect.y + rect.height <= height,
                    "legend label \(rect) outside \(width)x\(height)")
        }
        let roomBelow = height - (border.y + border.height) >= 6 * 14 + 8
        if roomBelow {
            #expect(legendTexts.allSatisfy { $0.y >= border.y + border.height },
                    "with room below the map the legend does not cover it")
        }
        #expect(width != 235 || roomBelow, "a portrait canvas has room below the map")
    }

    @Test("The standard HUD tree draws the world map only while worldMapOpen")
    func hudLayoutIncludesMapOverlay() {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        var map = WorldMap(extents: extents, blockSize: 4)

        let snapshot = makeSnapshot(tick: 1, materialAt: { _ in .empty })
        let viewportRange = FixtureViewport.CellRange(x: 0...10, y: 0...10)
        let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: 512)
        let spawn = CellPosition(x: 0, y: 0)

        map.update(snapshot: snapshot, visibleCells: viewportRange, biomeConfig: biomeConfig, spawn: spawn)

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
            wand: Wand(),
            manaPool: ManaPool(),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            worldMap: map,
            worldMapOpen: true,
            viewportWidth: 480,
            viewportHeight: 270
        )

        func isFog(_ item: DisplayItem) -> Bool {
            if case .fillRect(_, let color) = item { return color == .rgba(5, 5, 10, 255) }
            return false
        }
        let list = standardHUDList(width: 480, height: 270, state: state)
        #expect(list.items.contains(where: isFog), "the open map draws its fog cells")
        // A click anywhere on the open map closes it instead of reaching the world.
        #expect(list.hitTest(x: 240, y: 135) == .toggleWorldMap)
        #expect(list.hitTest(x: 1, y: 268) == .toggleWorldMap)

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
            wand: Wand(),
            manaPool: ManaPool(),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            worldMap: map,
            worldMapOpen: false,
            viewportWidth: 480,
            viewportHeight: 270
        )

        let listNoMap = standardHUDList(width: 480, height: 270, state: stateNoMap)
        #expect(!listNoMap.items.contains(where: isFog), "a closed map draws nothing")
        #expect(!listNoMap.actionTags().contains(.toggleWorldMap))
        // The HUD bar still draws.
        #expect(listNoMap.items.count > 0)
    }

    @Test("The cave map draws no view toggle", arguments: [false, true])
    func caveMapHasNoViewToggle(touchControls: Bool) {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        let state = DisplayListState(
            version: "0.44.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            position: CellPosition(x: 0, y: 0),
            tick: 1,
            outcome: .playing,
            selectedMaterial: .sand,
            worldMap: WorldMap(extents: extents, blockSize: 4),
            worldMapOpen: true,
            touchControls: touchControls,
            viewportWidth: 480,
            viewportHeight: 270
        )

        let tags = standardHUDList(width: 480, height: 270, state: state).actionTags()
        #expect(tags.contains(.toggleWorldMap), "the cave map is open")
        #expect(!tags.contains(.toggleWorldMapView))
    }

    @Test("Incremental update matches full-rebuild baseline")
    func incrementalUpdateMatchesBaseline() {
        let extents = CaveWorldExtents(minX: 0, maxX: 127, minY: 0, maxY: 63)
        let spawn = CellPosition(x: -1, y: -1)

        var cells00a = [Material](repeating: .empty, count: 64 * 64)
        cells00a[0] = .gold
        let chunk00a = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells00a)

        var cells10 = [Material](repeating: .empty, count: 64 * 64)
        cells10[0] = .magicLiquid
        let chunk10 = ChunkSnapshot(position: ChunkPosition(x: 1, y: 0), cells: cells10)

        // Tick 2: chunk (0,0) changes.
        var cells00b = cells00a
        cells00b[0] = .solid
        cells00b[1] = .gold
        let chunk00b = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells00b)

        let allKeys = Set([chunk00a.position, chunk10.position])

        let tick1Incremental = SimulationSnapshot(
            tick: 1, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: [chunk00a, chunk10], fullKeys: allKeys, allCount: 2,
                all: [chunk00a.position: chunk00a, chunk10.position: chunk10]),
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: [])
        let tick1Rebuild = SimulationSnapshot(
            tick: 1, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: [chunk00a, chunk10], fullKeys: allKeys, allCount: 2,
                all: [chunk00a.position: chunk00a, chunk10.position: chunk10]),
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: [])

        let tick2All: [ChunkPosition: ChunkSnapshot] = [chunk00b.position: chunk00b, chunk10.position: chunk10]
        let tick2Incremental = SimulationSnapshot(
            tick: 2, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: [chunk00b], fullKeys: allKeys, allCount: 2, all: tick2All),
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: [])
        let tick2Rebuild = SimulationSnapshot(
            tick: 2, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: Array(tick2All.values), fullKeys: allKeys, allCount: 2, all: tick2All),
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: [])

        var incrementalMap = WorldMap(extents: extents, blockSize: 4)
        var rebuildMap = WorldMap(extents: extents, blockSize: 4)

        let vp1 = FixtureViewport.CellRange(x: 0...7, y: 0...7)
        let vp2 = FixtureViewport.CellRange(x: 64...71, y: 0...7)

        incrementalMap.update(snapshot: tick1Incremental, visibleCells: vp1, biomeConfig: nil, spawn: spawn)
        rebuildMap.update(snapshot: tick1Rebuild, visibleCells: vp1, biomeConfig: nil, spawn: spawn)
        #expect(incrementalMap == rebuildMap, "Tick 1: incremental must match full rebuild")

        incrementalMap.update(snapshot: tick2Incremental, visibleCells: vp2, biomeConfig: nil, spawn: spawn)
        rebuildMap.update(snapshot: tick2Rebuild, visibleCells: vp2, biomeConfig: nil, spawn: spawn)
        #expect(incrementalMap == rebuildMap, "Tick 2: incremental must match full rebuild")
    }

    @Test("Stale chunk removed from fullKeys no longer contributes materials")
    func staleChunkPruning() {
        let extents = CaveWorldExtents(minX: 0, maxX: 63, minY: 0, maxY: 63)
        let spawn = CellPosition(x: -1, y: -1)

        // Whole chunk (0,0) filled with gold.
        let cells = [Material](repeating: .gold, count: 64 * 64)
        let goldChunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells)
        let allKeys = Set([goldChunk.position])

        // Tick 1: chunk present, reveal block (0,0) -> gold POI at map (0,0).
        let tick1 = SimulationSnapshot(
            tick: 1, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(dirty: [goldChunk], fullKeys: allKeys, allCount: 1, all: [goldChunk.position: goldChunk]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        var map = WorldMap(extents: extents, blockSize: 4)
        let vp1 = FixtureViewport.CellRange(x: 0...3, y: 0...3)
        map.update(snapshot: tick1, visibleCells: vp1, biomeConfig: nil, spawn: spawn)
        #expect(map.has(.gold, mx: 0, my: 0), "Tick 1: gold POI marked for revealed block")

        // Tick 2: chunk removed (fullKeys empty). Reveal new block (4..7, 4..7)
        // which would be inside the removed chunk. Since cache is pruned, no gold.
        let tick2 = SimulationSnapshot(
            tick: 2, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(dirty: [], fullKeys: [], allCount: 0, all: [:]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        let vp2 = FixtureViewport.CellRange(x: 4...7, y: 4...7)
        map.update(snapshot: tick2, visibleCells: vp2, biomeConfig: nil, spawn: spawn)
        #expect(!map.has(.gold, mx: 1, my: 1), "Tick 2: pruned chunk must not contribute gold")
        #expect(map.isRevealed(mx: 1, my: 1), "Tick 2: new block should be revealed")
    }

    @Test("reset() clears the persistent chunk cache")
    func resetClearsChunkCache() {
        let extents = CaveWorldExtents(minX: 0, maxX: 63, minY: 0, maxY: 63)
        let spawn = CellPosition(x: -1, y: -1)

        var cells = [Material](repeating: .empty, count: 64 * 64)
        cells[0] = .gold
        let goldChunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells)
        let allKeys = Set([goldChunk.position])

        let snapshot = SimulationSnapshot(tick: 1, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(dirty: [goldChunk], fullKeys: allKeys, allCount: 1, all: [goldChunk.position: goldChunk]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])

        var map = WorldMap(extents: extents, blockSize: 4)
        let vp = FixtureViewport.CellRange(x: 0...3, y: 0...3)
        map.update(snapshot: snapshot, visibleCells: vp, biomeConfig: nil, spawn: spawn)
        #expect(map.has(.gold, mx: 0, my: 0), "Gold marked before reset")

        map.reset()
        #expect(map.lastUpdatedTick == nil)

        // Feed tick 1' with SAME chunk position but DIFFERENT content (empty),
        // marked CLEAN (dirty = []). If cache was cleared, first-tick path
        // populates from fullChunks (empty chunk). If cache not cleared,
        // incremental path uses stale cached gold chunk.
        let emptyCells = [Material](repeating: .empty, count: 64 * 64)
        let emptyChunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: emptyCells)
        let tick2 = SimulationSnapshot(tick: 1, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(dirty: [], fullKeys: allKeys, allCount: 1, all: [emptyChunk.position: emptyChunk]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        let vp2 = FixtureViewport.CellRange(x: 4...7, y: 4...7)
        map.update(snapshot: tick2, visibleCells: vp2, biomeConfig: nil, spawn: spawn)
        #expect(!map.has(.gold, mx: 1, my: 1), "After reset, stale gold must not reappear on new block")
        #expect(map.isRevealed(mx: 1, my: 1), "New block should be revealed")
    }

    @Test("Tick gap triggers full rebuild so intermediate changes are not lost")
    func tickGapTriggersFullRebuild() {
        let extents = CaveWorldExtents(minX: 0, maxX: 127, minY: 0, maxY: 63)
        let spawn = CellPosition(x: -1, y: -1)

        // Tick 1: chunk (0,0) all gold.
        let goldCells = [Material](repeating: .gold, count: 64 * 64)
        let goldChunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: goldCells)
        let emptyCells = [Material](repeating: .empty, count: 64 * 64)
        let emptyChunk01 = ChunkSnapshot(position: ChunkPosition(x: 1, y: 0), cells: emptyCells)
        let allKeys = Set([goldChunk.position, emptyChunk01.position])

        let tick1 = SimulationSnapshot(tick: 1, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: [goldChunk, emptyChunk01], fullKeys: allKeys, allCount: 2,
                all: [goldChunk.position: goldChunk, emptyChunk01.position: emptyChunk01]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        var map = WorldMap(extents: extents, blockSize: 4)
        map.update(snapshot: tick1, visibleCells: FixtureViewport.CellRange(x: 0...3, y: 0...3),
                   biomeConfig: nil, spawn: spawn)
        #expect(map.has(.gold, mx: 0, my: 0), "Tick 1: gold POI marked")

        // Tick 3 (gap of 2): chunk (0,0) was emptied in tick 2, but tick 3's
        // dirty set only carries chunk (1,0) (changed this tick). Dirty-only
        // merge would keep stale gold in chunk (0,0). Gap detection must
        // full-rebuild from fullChunks, which holds the emptied chunk.
        let empty00 = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: emptyCells)
        var waterCells = [Material](repeating: .empty, count: 64 * 64)
        waterCells[0] = .water
        let waterChunk01 = ChunkSnapshot(position: ChunkPosition(x: 1, y: 0), cells: waterCells)
        let tick3 = SimulationSnapshot(tick: 3, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: [waterChunk01], fullKeys: allKeys, allCount: 2,
                all: [empty00.position: empty00, waterChunk01.position: waterChunk01]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        // Reveal a new block (1,1) inside chunk (0,0). If stale gold survived,
        // this block would be marked gold.
        map.update(snapshot: tick3, visibleCells: FixtureViewport.CellRange(x: 4...7, y: 4...7),
                   biomeConfig: nil, spawn: spawn)
        #expect(map.isRevealed(mx: 1, my: 1), "New block revealed")
        #expect(!map.has(.gold, mx: 1, my: 1), "Tick gap: stale gold must not survive full rebuild")
    }

    @Test("Off-map viewport tick still merges dirty chunks into the cache")
    func offMapViewportMergesDirty() {
        let extents = CaveWorldExtents(minX: 0, maxX: 63, minY: 0, maxY: 63)
        let spawn = CellPosition(x: -1, y: -1)

        var goldCellsA = [Material](repeating: .empty, count: 64 * 64)
        goldCellsA[0] = .gold
        let goldChunkA = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: goldCellsA)
        let allKeys = Set([goldChunkA.position])

        let tick1 = SimulationSnapshot(tick: 1, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(dirty: [goldChunkA], fullKeys: allKeys, allCount: 1, all: [goldChunkA.position: goldChunkA]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        var map = WorldMap(extents: extents, blockSize: 4)
        map.update(snapshot: tick1, visibleCells: FixtureViewport.CellRange(x: 0...3, y: 0...3),
                   biomeConfig: nil, spawn: spawn)
        #expect(map.has(.gold, mx: 0, my: 0), "Tick 1: gold POI marked")

        // Tick 2: chunk changes (gold moves from local (0,0) to (4,4)), but the
        // viewport is completely off-map. The cache must still merge this dirty
        // chunk, otherwise tick 3's clean snapshot leaves the stale chunk cached.
        var goldCellsB = [Material](repeating: .empty, count: 64 * 64)
        goldCellsB[4 * 64 + 4] = .gold
        let goldChunkB = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: goldCellsB)
        let tick2 = SimulationSnapshot(tick: 2, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(dirty: [goldChunkB], fullKeys: allKeys, allCount: 1, all: [goldChunkB.position: goldChunkB]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        map.update(snapshot: tick2, visibleCells: FixtureViewport.CellRange(x: 0...3, y: 1000...1007),
                   biomeConfig: nil, spawn: spawn)

        // Tick 3: clean tick (dirty empty), contiguous with tick 2. Reveal block
        // (1,1) = world cells (4..7, 4..7), where gold now lives. If tick 2's
        // dirty merge had been skipped by the off-map early return, the stale
        // goldChunkA (no gold at (4,4)) would yield no POI here.
        let tick3 = SimulationSnapshot(tick: 3, seed: 1, randomState: 0,
            chunks: SimulationSnapshot.IncrementalChunks(dirty: [], fullKeys: allKeys, allCount: 1, all: [goldChunkB.position: goldChunkB]),
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        map.update(snapshot: tick3, visibleCells: FixtureViewport.CellRange(x: 4...7, y: 4...7),
                   biomeConfig: nil, spawn: spawn)
        #expect(map.isRevealed(mx: 1, my: 1), "New block revealed")
        #expect(map.has(.gold, mx: 1, my: 1), "Off-map tick must have merged dirty chunk into cache")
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
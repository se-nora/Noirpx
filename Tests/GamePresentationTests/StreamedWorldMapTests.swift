import XCTest
@testable import GamePresentation
import SimulationCore

/// The streamed run's explored map (`StreamedWorldMap`) and its overlay
/// (`StreamedWorldMapOverlay`): reveal from the clamped camera view, marker
/// placement, legibility at the catalog canvases, memory, and draw budget.
final class StreamedWorldMapTests: XCTestCase {
    private let spawn = CellPosition(x: 8_192, y: -72)
    /// The catalog's landscape and portrait canvases.
    private let catalogSizes: [(width: Int, height: Int)] = [(895, 511), (235, 511)]
    /// A canvas whose drawn cells are 7 px, so markers sit inside their cell unclamped.
    private let largeSize = (width: 3_000, height: 2_500)

    // MARK: - Spawn and walk

    func testSpawnMarkerIsInStartCellBlock() throws {
        let map = StreamedWorldMap(spawn: spawn)
        XCTAssertEqual(StreamedWorldMap.column(forWorldX: spawn.x), 512)
        XCTAssertEqual(StreamedWorldMap.row(forWorldY: spawn.y), 4)

        let large = try overlay(map: map, size: largeSize, character: nil)
        XCTAssertEqual(large.layout.cell, 7)
        let expected = drawnCell(of: spawn, layout: large.layout)
        let marker = try XCTUnwrap(spawnMarker(large.items))
        XCTAssertTrue(expected.contains(x: marker.x + marker.width / 2, y: marker.y + marker.height / 2),
                      "marker \(marker) centered in drawn cell \(expected)")

        for size in catalogSizes {
            let drawn = try overlay(map: map, size: size, character: nil)
            let marker = try XCTUnwrap(spawnMarker(drawn.items))
            XCTAssertTrue(Self.intersects(marker, drawnCell(of: spawn, layout: drawn.layout)), "\(size)")
            XCTAssertTrue(Self.encloses(drawn.layout.mapRect, marker), "\(size)")
        }
    }

    func testScriptedWalkIsExplored() throws {
        var tracker = StreamedWorldMapTracker()
        var path: [CellPosition] = []
        var position = spawn
        // Down 3,000 cells, then 2,000 cells left, then down again.
        for _ in 0..<300 { position = CellPosition(x: position.x, y: position.y - 10); path.append(position) }
        for _ in 0..<200 { position = CellPosition(x: position.x - 10, y: position.y); path.append(position) }
        for _ in 0..<100 { position = CellPosition(x: position.x, y: position.y - 10); path.append(position) }
        for cell in [spawn] + path {
            tracker.update(runGeneration: 1, spawn: spawn,
                           visibleCells: StreamedWorldMap.visibleCells(center: cell, columns: 509, rows: 291,
                                                                       worldBounds: StreamedWorldMap.worldCells))
        }
        let map = try XCTUnwrap(tracker.map)
        XCTAssertEqual(map.spawn, spawn)
        for cell in [spawn] + path {
            XCTAssertTrue(map.isExplored(column: StreamedWorldMap.column(forWorldX: cell.x),
                                         row: StreamedWorldMap.row(forWorldY: cell.y)), "\(cell)")
        }
        XCTAssertFalse(map.isExplored(column: 1_000, row: 2_000), "far corner stays fogged")

        // Each walked cell's drawn cell lies in an explored run.
        for size in catalogSizes {
            let drawn = try overlay(map: map, size: size, character: position)
            let runs = fills(drawn.items, color: StreamedWorldMapOverlay.exploredColor)
                .filter { Self.encloses(drawn.layout.mapRect, $0) }
            for cell in [spawn] + path {
                let rect = drawnCell(of: cell, layout: drawn.layout)
                XCTAssertTrue(runs.contains { Self.encloses($0, rect) }, "\(cell) at \(size)")
            }
        }
    }

    // MARK: - Edges

    func testEdgesPlaceMarkersInCorrectCellInsideMap() throws {
        XCTAssertEqual(StreamedWorldMap.row(forWorldY: -1), 0)
        XCTAssertEqual(StreamedWorldMap.row(forWorldY: -32_768), 2_047)
        XCTAssertEqual(StreamedWorldMap.column(forWorldX: 0), 0)
        XCTAssertEqual(StreamedWorldMap.column(forWorldX: 16_383), 1_023)
        XCTAssertEqual(StreamedWorldMap.row(forWorldY: 0), 0, "above the world clamps to the top row")
        XCTAssertEqual(StreamedWorldMap.row(forWorldY: -40_000), 2_047, "below the world clamps to the bottom row")
        XCTAssertEqual(StreamedWorldMap.column(forWorldX: -5), 0)
        XCTAssertEqual(StreamedWorldMap.column(forWorldX: 20_000), 1_023)

        let edges = [
            CellPosition(x: 8_192, y: -1), CellPosition(x: 8_192, y: -32_768),
            CellPosition(x: 0, y: -5_000), CellPosition(x: 16_383, y: -5_000),
            CellPosition(x: 0, y: -1), CellPosition(x: 16_383, y: -1),
            CellPosition(x: 0, y: -32_768), CellPosition(x: 16_383, y: -32_768),
        ]
        for edge in edges {
            var map = StreamedWorldMap(spawn: edge)
            map.reveal(FixtureViewport.CellRange(x: edge.x...edge.x, y: edge.y...edge.y))
            XCTAssertTrue(map.isExplored(column: StreamedWorldMap.column(forWorldX: edge.x),
                                         row: StreamedWorldMap.row(forWorldY: edge.y)), "\(edge)")

            let large = try overlay(map: map, size: largeSize, character: edge)
            let expected = drawnCell(of: edge, layout: large.layout)
            for marker in [try XCTUnwrap(spawnMarker(large.items)), try XCTUnwrap(characterMarker(large.items))] {
                XCTAssertTrue(expected.contains(x: marker.x + marker.width / 2, y: marker.y + marker.height / 2),
                              "\(edge): marker \(marker) centered in \(expected)")
                XCTAssertTrue(Self.encloses(large.layout.mapRect, marker), "\(edge)")
            }
            for size in catalogSizes {
                let drawn = try overlay(map: map, size: size, character: edge)
                let cell = drawnCell(of: edge, layout: drawn.layout)
                for marker in [try XCTUnwrap(spawnMarker(drawn.items)), try XCTUnwrap(characterMarker(drawn.items))] {
                    XCTAssertTrue(Self.intersects(marker, cell), "\(edge) at \(size): \(marker) covers \(cell)")
                    XCTAssertTrue(Self.encloses(drawn.layout.mapRect, marker), "\(edge) at \(size)")
                }
            }
        }

        // Outside the world, the character marker clamps to the edge cell.
        let map = StreamedWorldMap(spawn: spawn)
        for (outside, inside) in [(CellPosition(x: 100, y: 0), CellPosition(x: 100, y: -1)),
                                  (CellPosition(x: 100, y: -40_000), CellPosition(x: 100, y: -32_768))] {
            let clamped = try XCTUnwrap(characterMarker(try overlay(map: map, size: largeSize, character: outside).items))
            let edge = try XCTUnwrap(characterMarker(try overlay(map: map, size: largeSize, character: inside).items))
            XCTAssertEqual(clamped, edge, "\(outside)")
        }
    }

    // MARK: - Legibility

    func testMapIsLegibleAtLandscapeAndPortrait() throws {
        var map = StreamedWorldMap(spawn: spawn)
        let character = CellPosition(x: 6_000, y: -9_000)
        map.reveal(FixtureViewport.CellRange(x: 7_900...8_500, y: -9_100 ... -1))
        for size in catalogSizes {
            let drawn = try overlay(map: map, size: size, character: character)
            let layout = drawn.layout
            for rect in drawn.items.compactMap(\.frame) {
                XCTAssertGreaterThanOrEqual(rect.x, 0, "\(size) \(rect)")
                XCTAssertGreaterThanOrEqual(rect.y, 0, "\(size) \(rect)")
                XCTAssertLessThanOrEqual(rect.x + rect.width, size.width, "\(size) \(rect)")
                XCTAssertLessThanOrEqual(rect.y + rect.height, size.height, "\(size) \(rect)")
            }
            // The whole world fits: every drawn column and row is on the map.
            XCTAssertGreaterThanOrEqual(layout.columns * layout.step, StreamedWorldMap.columns)
            XCTAssertGreaterThanOrEqual(layout.rows * layout.step, StreamedWorldMap.rows)

            let spawnRect = try XCTUnwrap(spawnMarker(drawn.items))
            let characterRect = try XCTUnwrap(characterMarker(drawn.items))
            for marker in [spawnRect, characterRect] {
                XCTAssertGreaterThanOrEqual(marker.width, 3, "\(size)")
                XCTAssertGreaterThanOrEqual(marker.height, 3, "\(size)")
                XCTAssertTrue(Self.encloses(layout.mapRect, marker), "\(size): marker clear of the border")
                for legend in legendRects(drawn.items) {
                    XCTAssertFalse(Self.intersects(marker, legend), "\(size): \(marker) under legend \(legend)")
                }
            }
            XCTAssertFalse(Self.intersects(spawnRect, characterRect), "\(size): markers apart")
            XCTAssertNotEqual(StreamedWorldMapOverlay.spawnColor, StreamedWorldMapOverlay.characterColor)
            XCTAssertNotEqual(StreamedWorldMapOverlay.spawnColor, StreamedWorldMapOverlay.exploredColor)
            XCTAssertNotEqual(StreamedWorldMapOverlay.characterColor, StreamedWorldMapOverlay.exploredColor)

            let border = try XCTUnwrap(borderRect(drawn.items))
            for legend in legendRects(drawn.items) {
                XCTAssertFalse(Self.intersects(legend, border), "\(size): legend \(legend) over the map \(border)")
            }
            XCTAssertEqual(texts(drawn.items), ["Explored", "Spawn", "You"], "\(size)")

            // Coincident markers: the character draws last, on top.
            let coincident = try overlay(map: map, size: size, character: spawn)
            let last = try XCTUnwrap(coincident.items.last)
            guard case .fillRect(let rect, let color) = last else { return XCTFail("\(last)") }
            XCTAssertEqual(color, StreamedWorldMapOverlay.characterColor)
            let spawnIndex = try XCTUnwrap(coincident.items.firstIndex { item in
                if case .fillRect(let rect, StreamedWorldMapOverlay.spawnColor) = item {
                    return rect.width == StreamedWorldMapOverlay.markerSide
                }
                return false
            })
            XCTAssertLessThan(spawnIndex, coincident.items.count - 1)
            XCTAssertTrue(Self.intersects(rect, try XCTUnwrap(spawnMarker(coincident.items))), "\(size)")
        }
    }

    func testTouchControlsDoNotCoverMap() throws {
        let touchTags = (TouchControlsComponent.topLeft + TouchControlsComponent.topLeftSecondRow
            + TouchControlsComponent.bottomLeft + TouchControlsComponent.bottomRight).map(\.tag)
        var map = StreamedWorldMap(spawn: spawn)
        map.reveal(FixtureViewport.CellRange(x: 0...16_383, y: -32_768 ... -1))
        for size in catalogSizes {
            let state = DisplayListState(
                version: "test", worldKind: .streamed, seed: 7, worldWidth: 16_384, worldHeight: 32_768,
                position: CellPosition(x: 2_000, y: -30_000), tick: 10, depth: 29_999, outcome: .playing,
                selectedMaterial: .sand, streamedWorldMap: map, worldMapOpen: true, touchControls: true,
                viewportWidth: size.width, viewportHeight: size.height)
            let items = standardHUDList(width: size.width, height: size.height, state: state).items
            let screen = DisplayRect(x: 0, y: 0, width: size.width, height: size.height)
            // Touch buttons; the map's own canvas-wide toggle region is not one.
            let touchRegions = items.compactMap { item -> DisplayRect? in
                if case .hitRegion(let rect, let tag) = item, touchTags.contains(tag), rect != screen { return rect }
                return nil
            }
            XCTAssertEqual(touchRegions.count, touchTags.count, "\(size): touch controls drawn")
            let border = try XCTUnwrap(borderRect(items), "\(size)")
            let markers = [try XCTUnwrap(spawnMarker(items)), try XCTUnwrap(characterMarker(items))]
            XCTAssertEqual(texts(items).filter { ["Explored", "Spawn", "You"].contains($0) },
                           ["Explored", "Spawn", "You"], "\(size): legend kept")
            for region in touchRegions {
                XCTAssertFalse(Self.intersects(region, border), "\(size): \(region) over map \(border)")
                for marker in markers {
                    XCTAssertFalse(Self.intersects(region, marker), "\(size): \(region) over marker \(marker)")
                }
            }
        }
    }

    // MARK: - Reveal

    func testRevealMatchesClampedViewport() throws {
        let bounds = StreamedWorldMap.worldCells
        let centers = [
            spawn,
            CellPosition(x: 0, y: -5_000),
            CellPosition(x: 16_383, y: -5_000),
            CellPosition(x: 8_192, y: -32_768),
        ]
        // Drawables of the catalog canvases at 2x, as the renderer sees them.
        for drawable in [(width: 1_790.0, height: 1_022.0), (width: 470.0, height: 1_022.0)] {
            for center in centers {
                let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: drawable.width,
                                                             drawableHeight: drawable.height,
                                                             center: center,
                                                             longEdgeCells: FixtureViewport.longEdgeCells,
                                                             worldBounds: bounds))
                let expected = viewport.visibleCellRange
                let range = try XCTUnwrap(StreamedWorldMap.visibleCells(center: center, columns: viewport.columns,
                                                                        rows: viewport.rows, worldBounds: bounds))
                XCTAssertEqual(range, expected, "\(drawable) \(center)")
                XCTAssertTrue(bounds.x.contains(range.x.lowerBound) && bounds.x.contains(range.x.upperBound))
                XCTAssertTrue(bounds.y.contains(range.y.lowerBound) && bounds.y.contains(range.y.upperBound))

                var map = StreamedWorldMap(spawn: center)
                map.reveal(range)
                let columns = StreamedWorldMap.column(forWorldX: range.x.lowerBound)
                    ... StreamedWorldMap.column(forWorldX: range.x.upperBound)
                let rows = StreamedWorldMap.row(forWorldY: range.y.upperBound)
                    ... StreamedWorldMap.row(forWorldY: range.y.lowerBound)
                for row in rows {
                    for column in columns {
                        XCTAssertTrue(map.isExplored(column: column, row: row), "\(drawable) \(center) \(column),\(row)")
                    }
                }
                XCTAssertEqual(map.exploredCount, columns.count * rows.count, "only the shown blocks")
            }
        }
    }

    // MARK: - Cost

    func testMemoryStaysUnderCap() {
        let fresh = StreamedWorldMap(spawn: spawn)
        var map = fresh
        func window(_ x: Int, _ y: Int) -> FixtureViewport.CellRange {
            FixtureViewport.CellRange(x: x - 32...x + 31, y: y - 18...y + 17)
        }
        for y in stride(from: -1, through: -32_768, by: -8) {
            map.reveal(window(8_192, y))
        }
        for y in [-1, -16_384, -32_768] {
            for x in stride(from: 0, through: 16_383, by: 32) {
                map.reveal(window(x, y))
            }
        }
        XCTAssertGreaterThan(map.exploredCount, 0)
        XCTAssertEqual(map.explored.count, 32_768)
        XCTAssertEqual(map.explored.capacity, fresh.explored.capacity, "the word buffer is never resized")
        XCTAssertLessThanOrEqual(map.retainedBytes, StreamedWorldMap.retainedByteCap,
                                 "capacity \(map.explored.capacity) words")
        XCTAssertLessThanOrEqual(StreamedWorldMap.retainedByteCap, 2 * 1_024 * 1_024)
    }

    func testDrawItemsStayUnderBudget() throws {
        var full = StreamedWorldMap(spawn: spawn)
        full.reveal(StreamedWorldMap.worldCells)
        XCTAssertEqual(full.exploredCount, StreamedWorldMap.columns * StreamedWorldMap.rows)
        for size in catalogSizes + [(width: 1_600, height: 900)] {
            let screen = DisplayRect(x: 0, y: 0, width: size.width, height: size.height)
            let layout = try XCTUnwrap(StreamedWorldMapOverlay.layout(fitRect: screen))
            var checkerboard = StreamedWorldMap(spawn: spawn)
            for row in 0..<layout.rows {
                for column in stride(from: row % 2, to: layout.columns, by: 2) {
                    let x = column * layout.step * StreamedWorldMap.blockSize
                    let y = -1 - row * layout.step * StreamedWorldMap.blockSize
                    checkerboard.reveal(FixtureViewport.CellRange(x: x...x, y: y...y))
                }
            }
            for map in [full, checkerboard] {
                // The component adds one hit region.
                let count = try overlay(map: map, size: size, character: spawn).items.count + 1
                XCTAssertLessThanOrEqual(count, 33_000, "\(size)")
            }
            let runs = fills(try overlay(map: checkerboard, size: size, character: nil).items,
                             color: StreamedWorldMapOverlay.exploredColor).count
            XCTAssertGreaterThanOrEqual(runs, layout.rows * (layout.columns / 2), "\(size): one run per drawn cell")
        }
    }

    // MARK: - Helpers

    private func overlay(map: StreamedWorldMap, size: (width: Int, height: Int),
                         character: CellPosition?) throws -> (items: [DisplayItem], layout: StreamedWorldMapOverlay.Layout) {
        let screen = DisplayRect(x: 0, y: 0, width: size.width, height: size.height)
        let layout = try XCTUnwrap(StreamedWorldMapOverlay.layout(fitRect: screen))
        return (StreamedWorldMapOverlay.makeItems(map: map, screenRect: screen, character: character), layout)
    }

    private func drawnCell(of cell: CellPosition, layout: StreamedWorldMapOverlay.Layout) -> DisplayRect {
        layout.cellRect(column: StreamedWorldMap.column(forWorldX: cell.x) / layout.step,
                        row: StreamedWorldMap.row(forWorldY: cell.y) / layout.step)
    }

    private func fills(_ items: [DisplayItem], color: DisplayColor) -> [DisplayRect] {
        items.compactMap { item in
            if case .fillRect(let rect, color) = item { return rect }
            return nil
        }
    }

    private func spawnMarker(_ items: [DisplayItem]) -> DisplayRect? {
        let side = StreamedWorldMapOverlay.markerSide
        return fills(items, color: StreamedWorldMapOverlay.spawnColor).last { $0.width == side && $0.height == side }
    }

    private func characterMarker(_ items: [DisplayItem]) -> DisplayRect? {
        let side = StreamedWorldMapOverlay.markerSide
        return fills(items, color: StreamedWorldMapOverlay.characterColor).last { $0.width == side && $0.height == side }
    }

    /// The map border: the first border-styled stroke after the map's backdrop.
    private func borderRect(_ items: [DisplayItem]) -> DisplayRect? {
        guard let backdrop = items.firstIndex(where: { item in
            if case .fillRect(_, StreamedWorldMapOverlay.backdropColor) = item { return true }
            return false
        }) else { return nil }
        return items[backdrop...].compactMap { item -> DisplayRect? in
            if case .strokeRect(let rect, StreamedWorldMapOverlay.borderColor, StreamedWorldMapOverlay.borderWidth) = item {
                return rect
            }
            return nil
        }.first
    }

    /// Legend swatches and labels.
    private func legendRects(_ items: [DisplayItem]) -> [DisplayRect] {
        let side = StreamedWorldMapOverlay.legendSwatchSide
        return items.compactMap { item -> DisplayRect? in
            switch item {
            case .text(let rect, _, _): return rect
            case .fillRect(let rect, _) where rect.width == side && rect.height == side: return rect
            default: return nil
            }
        }
    }

    private func texts(_ items: [DisplayItem]) -> [String] {
        items.flatMap { item -> [String] in
            if case .text(_, let runs, _) = item { return runs.map(\.text) }
            return []
        }
    }

    private static func intersects(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    /// Whether `inner` lies inside `outer`.
    private static func encloses(_ outer: DisplayRect, _ inner: DisplayRect) -> Bool {
        inner.x >= outer.x && inner.y >= outer.y
            && inner.x + inner.width <= outer.x + outer.width && inner.y + inner.height <= outer.y + outer.height
    }
}

/// One explored map per run generation, cleared on reset, never revived by a
/// late bundle.
final class StreamedWorldMapTrackerTests: XCTestCase {
    private let spawn = CellPosition(x: 8_192, y: -72)

    private func view(_ center: CellPosition) -> FixtureViewport.CellRange? {
        StreamedWorldMap.visibleCells(center: center, columns: 509, rows: 291, worldBounds: StreamedWorldMap.worldCells)
    }

    func testNewGenerationReplacesMap() throws {
        var tracker = StreamedWorldMapTracker()
        XCTAssertNil(tracker.map)
        tracker.update(runGeneration: 1, spawn: spawn, visibleCells: view(spawn))
        XCTAssertEqual(tracker.generation, 1)
        XCTAssertGreaterThan(try XCTUnwrap(tracker.map).exploredCount, 0)

        let otherSpawn = CellPosition(x: 4_000, y: -72)
        tracker.update(runGeneration: 2, spawn: otherSpawn, visibleCells: nil)
        let map = try XCTUnwrap(tracker.map)
        XCTAssertEqual(tracker.generation, 2)
        XCTAssertEqual(map.spawn, otherSpawn)
        XCTAssertEqual(map.exploredCount, 0)
    }

    func testSameSeedRestartClearsExploredArea() throws {
        let deep = CellPosition(x: spawn.x, y: -6_000)
        var tracker = StreamedWorldMapTracker()
        tracker.update(runGeneration: 1, spawn: spawn, visibleCells: view(spawn))
        let atStart = try XCTUnwrap(tracker.map)
        tracker.update(runGeneration: 1, spawn: spawn, visibleCells: view(deep))
        XCTAssertTrue(try XCTUnwrap(tracker.map).isExplored(column: 512, row: StreamedWorldMap.row(forWorldY: deep.y)))

        // Restart: same seed and start, a new generation, with or without a reset first.
        var restarted = tracker
        restarted.update(runGeneration: 2, spawn: spawn, visibleCells: view(spawn))
        XCTAssertEqual(restarted.map?.explored, atStart.explored)
        tracker.reset()
        tracker.update(runGeneration: 2, spawn: spawn, visibleCells: view(spawn))
        XCTAssertEqual(tracker.map?.explored, atStart.explored)
        XCTAssertFalse(try XCTUnwrap(tracker.map).isExplored(column: 512, row: StreamedWorldMap.row(forWorldY: deep.y)))
    }

    func testLateBundleAfterResetIsIgnored() {
        var tracker = StreamedWorldMapTracker()
        tracker.update(runGeneration: 3, spawn: spawn, visibleCells: view(spawn))
        tracker.reset()
        XCTAssertNil(tracker.map)
        XCTAssertEqual(tracker.retiredGeneration, 3)
        tracker.update(runGeneration: 3, spawn: spawn, visibleCells: view(spawn))
        XCTAssertNil(tracker.map, "a late bundle of the cleared run")
        tracker.update(runGeneration: 2, spawn: spawn, visibleCells: view(spawn))
        XCTAssertNil(tracker.map, "an older bundle")
        tracker.reset()
        XCTAssertEqual(tracker.retiredGeneration, 3, "a reset without a map keeps the retired generation")
        tracker.update(runGeneration: 4, spawn: spawn, visibleCells: view(spawn))
        XCTAssertEqual(tracker.generation, 4)
        XCTAssertNotNil(tracker.map)
    }

    func testCaveSwitchLeavesNoMap() {
        var tracker = StreamedWorldMapTracker()
        tracker.update(runGeneration: 1, spawn: spawn, visibleCells: view(spawn))
        XCTAssertNotNil(tracker.map)
        tracker.reset()
        XCTAssertNil(tracker.map)
        XCTAssertNil(tracker.generation)

        let state = DisplayListState(
            version: "test", worldKind: .cave, seed: 7, worldWidth: 800, worldHeight: 450,
            position: CellPosition(x: 10, y: 10), tick: 10, outcome: .playing, selectedMaterial: .sand,
            streamedWorldMap: tracker.map, worldMapOpen: true, viewportWidth: 895, viewportHeight: 511)
        var component = WorldMapComponent()
        var list = DisplayList(width: 895, height: 511)
        component.renderScaled(into: &list, state: state,
                               provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        XCTAssertEqual(list.items, [], "no map to draw")
    }
}

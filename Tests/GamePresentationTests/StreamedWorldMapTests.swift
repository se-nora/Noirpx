import XCTest
@testable import GamePresentation
import SimulationCore

/// The streamed run's explored map (`StreamedWorldMap`) and its overlay
/// (`StreamedWorldMapOverlay`): reveal from the clamped camera view, marker
/// placement, legibility at the catalog canvases, the local and world views,
/// the view toggle, memory, and draw budget.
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

        let large = try overlay(map: map, size: largeSize, character: nil, view: .world)
        XCTAssertEqual(large.layout.cell, 7)
        let expected = try drawnCell(of: spawn, layout: large.layout)
        let marker = try XCTUnwrap(spawnMarker(large.items))
        XCTAssertTrue(expected.contains(x: marker.x + marker.width / 2, y: marker.y + marker.height / 2),
                      "marker \(marker) centered in drawn cell \(expected)")

        for size in catalogSizes {
            let drawn = try overlay(map: map, size: size, character: nil, view: .world)
            let marker = try XCTUnwrap(spawnMarker(drawn.items))
            XCTAssertTrue(Self.intersects(marker, try drawnCell(of: spawn, layout: drawn.layout)), "\(size)")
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
                           visibleCells: StreamedWorldMap.visibleCells(center: cell, columns: FixtureViewport.longEdgeCells, rows: 244,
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
            let drawn = try overlay(map: map, size: size, character: position, view: .world)
            let runs = exploredRuns(drawn.items, in: drawn.layout.mapRect)
            for cell in [spawn] + path {
                let rect = try drawnCell(of: cell, layout: drawn.layout)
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

            let large = try overlay(map: map, size: largeSize, character: edge, view: .world)
            let expected = try drawnCell(of: edge, layout: large.layout)
            for marker in [try XCTUnwrap(spawnMarker(large.items)), try XCTUnwrap(characterMarker(large.items))] {
                XCTAssertTrue(expected.contains(x: marker.x + marker.width / 2, y: marker.y + marker.height / 2),
                              "\(edge): marker \(marker) centered in \(expected)")
                XCTAssertTrue(Self.encloses(large.layout.mapRect, marker), "\(edge)")
            }
            for size in catalogSizes {
                let drawn = try overlay(map: map, size: size, character: edge, view: .world)
                let cell = try drawnCell(of: edge, layout: drawn.layout)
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
            let clamped = try XCTUnwrap(characterMarker(
                try overlay(map: map, size: largeSize, character: outside, view: .world).items))
            let edge = try XCTUnwrap(characterMarker(
                try overlay(map: map, size: largeSize, character: inside, view: .world).items))
            XCTAssertEqual(clamped, edge, "\(outside)")
        }
    }

    // MARK: - Legibility

    func testMapIsLegibleAtLandscapeAndPortrait() throws {
        var map = StreamedWorldMap(spawn: spawn)
        let character = CellPosition(x: 6_000, y: -9_000)
        map.reveal(FixtureViewport.CellRange(x: 7_900...8_500, y: -9_100 ... -1))
        for size in catalogSizes {
            let drawn = try overlay(map: map, size: size, character: character, view: .world)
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
            XCTAssertEqual(texts(drawn.items), ["Explored", "Spawn", "You", "LOCAL"], "\(size)")

            // Coincident markers: the character draws last, on top.
            let coincident = try overlay(map: map, size: size, character: spawn, view: .world)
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
            for view in StreamedWorldMapView.allCases {
                let items = componentItems(size: size, touch: true, view: view, map: map,
                                           character: CellPosition(x: 2_000, y: -30_000))
                let screen = DisplayRect(x: 0, y: 0, width: size.width, height: size.height)
                // Touch buttons; the map's own canvas-wide toggle region is not one.
                let touchRegions = items.compactMap { item -> DisplayRect? in
                    if case .hitRegion(let rect, let tag) = item, touchTags.contains(tag), rect != screen { return rect }
                    return nil
                }
                XCTAssertEqual(touchRegions.count, touchTags.count, "\(size): touch controls drawn")
                let border = try XCTUnwrap(borderRect(items), "\(size)")
                var markers = [try XCTUnwrap(characterMarker(items))]
                if view == .world {
                    markers.append(try XCTUnwrap(spawnMarker(items)))
                } else {
                    XCTAssertNil(spawnMarker(items), "\(size): spawn is far outside the local window")
                }
                let labels = ["Explored", "Spawn", "You", "LOCAL", "WORLD"]
                XCTAssertEqual(texts(items).filter { labels.contains($0) },
                               ["Explored", "Spawn", "You", view == .local ? "WORLD" : "LOCAL"],
                               "\(size) \(view): legend kept")
                let toggle = try XCTUnwrap(toggleRegion(items), "\(size) \(view)")
                for region in touchRegions {
                    XCTAssertFalse(Self.intersects(region, border), "\(size): \(region) over map \(border)")
                    XCTAssertFalse(Self.intersects(region, toggle), "\(size) \(view): \(region) over toggle \(toggle)")
                    for marker in markers {
                        XCTAssertFalse(Self.intersects(region, marker), "\(size): \(region) over marker \(marker)")
                    }
                }
            }
        }
    }

    // MARK: - Local view

    func testLocalViewShowsOneCameraViewReadably() throws {
        // 32 x 20 blocks, about what the camera shows, around the character.
        let character = CellPosition(x: 8_192, y: -5_000)
        var map = StreamedWorldMap(spawn: spawn)
        let column = StreamedWorldMap.column(forWorldX: character.x)
        let row = StreamedWorldMap.row(forWorldY: character.y)
        let side = StreamedWorldMap.blockSize
        map.reveal(FixtureViewport.CellRange(x: (column - 16) * side...(column + 16) * side - 1,
                                             y: -(row + 10) * side ... -(row - 10) * side - 1))
        XCTAssertEqual(map.exploredCount, 32 * 20)

        let windows: [(size: (width: Int, height: Int), touch: Bool, columns: Int, rows: Int)] = [
            (catalogSizes[0], false, 197, 119), (catalogSizes[0], true, 197, 79),
            (catalogSizes[1], false, 50, 105), (catalogSizes[1], true, 50, 65),
        ]
        for window in windows {
            let label = "\(window.size) touch \(window.touch)"
            let layout = try componentLayout(size: window.size, touch: window.touch, view: .local,
                                             map: map, character: character)
            XCTAssertEqual(layout.step, 1, label)
            XCTAssertEqual(layout.cell, 4, label)
            XCTAssertEqual(layout.columns, window.columns, label)
            XCTAssertEqual(layout.rows, window.rows, label)

            let items = componentItems(size: window.size, touch: window.touch, view: .local,
                                       map: map, character: character)
            let runs = exploredRuns(items, in: layout.mapRect)
            let left = try XCTUnwrap(runs.map(\.x).min())
            let top = try XCTUnwrap(runs.map(\.y).min())
            var right = left
            var bottom = top
            for run in runs {
                right = max(right, run.x + run.width)
                bottom = max(bottom, run.y + run.height)
            }
            let width = right - left
            let height = bottom - top
            XCTAssertEqual(width, 32 * layout.cell, label)
            XCTAssertEqual(height, 20 * layout.cell, label)
            XCTAssertGreaterThanOrEqual(width, 24, label)
            XCTAssertGreaterThanOrEqual(height, 16, label)
        }
    }

    func testLocalWindowCentresAndShiftsAtWorldEdges() throws {
        let middle = CellPosition(x: 8_192, y: -16_000)
        let corners = [
            CellPosition(x: 0, y: -1), CellPosition(x: 16_383, y: -1),
            CellPosition(x: 0, y: -32_768), CellPosition(x: 16_383, y: -32_768),
        ]
        let map = StreamedWorldMap(spawn: spawn)
        for size in catalogSizes {
            for touch in [false, true] {
                let label = "\(size) touch \(touch)"
                let centred = try componentLayout(size: size, touch: touch, view: .local, map: map, character: middle)
                XCTAssertGreaterThanOrEqual(centred.columns, StreamedWorldMapOverlay.minimumLocalColumns, label)
                XCTAssertGreaterThanOrEqual(centred.rows, StreamedWorldMapOverlay.minimumLocalRows, label)
                for character in [middle] + corners {
                    let layout = try componentLayout(size: size, touch: touch, view: .local,
                                                     map: map, character: character)
                    XCTAssertEqual(layout.cell, centred.cell, "\(label) \(character)")
                    XCTAssertEqual(layout.mapRect, centred.mapRect, "\(label) \(character)")
                    XCTAssertGreaterThanOrEqual(layout.originColumn, 0, "\(label) \(character)")
                    XCTAssertGreaterThanOrEqual(layout.originRow, 0, "\(label) \(character)")
                    XCTAssertLessThanOrEqual(layout.originColumn + layout.columns, StreamedWorldMap.columns,
                                             "\(label) \(character)")
                    XCTAssertLessThanOrEqual(layout.originRow + layout.rows, StreamedWorldMap.rows,
                                             "\(label) \(character)")

                    let items = componentItems(size: size, touch: touch, view: .local,
                                               map: map, character: character)
                    let marker = try XCTUnwrap(characterMarker(items), "\(label) \(character)")
                    XCTAssertTrue(Self.encloses(layout.mapRect, marker), "\(label) \(character)")
                    let cell = try drawnCell(of: character, layout: layout)
                    XCTAssertTrue(Self.intersects(marker, cell), "\(label) \(character): \(marker) covers \(cell)")
                }
                let held = try XCTUnwrap(centred.drawnCell(
                    blockColumn: StreamedWorldMap.column(forWorldX: middle.x),
                    blockRow: StreamedWorldMap.row(forWorldY: middle.y)), label)
                XCTAssertLessThanOrEqual(abs(held.column - centred.columns / 2), 1, label)
                XCTAssertLessThanOrEqual(abs(held.row - centred.rows / 2), 1, label)
            }
        }
    }

    func testLocalExploredBlocksMatchPositions() throws {
        // A zigzag descent from the spawn.
        var map = StreamedWorldMap(spawn: spawn)
        var character = spawn
        for step in 0..<40 {
            character = CellPosition(x: spawn.x + (step % 8) * 40, y: spawn.y - step * 37)
            map.reveal(FixtureViewport.CellRange(x: character.x - 30...character.x + 30,
                                                 y: character.y - 20...character.y + 20))
        }
        for size in catalogSizes {
            for touch in [false, true] {
                let label = "\(size) touch \(touch)"
                let layout = try componentLayout(size: size, touch: touch, view: .local,
                                                 map: map, character: character)
                let items = componentItems(size: size, touch: touch, view: .local, map: map, character: character)
                let runs = Dictionary(grouping: exploredRuns(items, in: layout.mapRect), by: \.y)
                var explored = 0
                var mismatches: [String] = []
                for row in 0..<layout.rows {
                    for column in 0..<layout.columns {
                        let rect = layout.cellRect(column: column, row: row)
                        let isExplored = map.isExplored(column: layout.originColumn + column,
                                                        row: layout.originRow + row)
                        if isExplored { explored += 1 }
                        if (runs[rect.y] ?? []).contains(where: { Self.encloses($0, rect) }) != isExplored {
                            mismatches.append("\(column),\(row)")
                        }
                    }
                }
                XCTAssertTrue(mismatches.isEmpty, "\(label): \(mismatches.prefix(5))")
                XCTAssertGreaterThan(explored, 0, label)
                XCTAssertLessThan(explored, layout.columns * layout.rows, label)
            }
        }
    }

    func testLocalSpawnMarkerOnlyInsideWindow() throws {
        let map = StreamedWorldMap(spawn: spawn)
        let spawnRow = StreamedWorldMap.row(forWorldY: spawn.y)
        for size in catalogSizes {
            for touch in [false, true] {
                let label = "\(size) touch \(touch)"
                func drawsSpawn(_ character: CellPosition) -> Bool {
                    spawnMarker(componentItems(size: size, touch: touch, view: .local,
                                               map: map, character: character)) != nil
                }
                XCTAssertTrue(drawsSpawn(spawn), label)
                XCTAssertFalse(drawsSpawn(CellPosition(x: spawn.x, y: -20_000)), "\(label): far below")
                XCTAssertFalse(drawsSpawn(CellPosition(x: 100, y: spawn.y)), "\(label): far left")

                // The last character row whose window still holds the spawn's row.
                let rows = try componentLayout(size: size, touch: touch, view: .local,
                                               map: map, character: spawn).rows
                let deepest = spawnRow + rows / 2
                XCTAssertTrue(drawsSpawn(CellPosition(x: spawn.x, y: -(deepest * StreamedWorldMap.blockSize + 1))),
                              "\(label): spawn on the window's first row")
                let below = CellPosition(x: spawn.x, y: -((deepest + 1) * StreamedWorldMap.blockSize + 1))
                XCTAssertFalse(drawsSpawn(below), "\(label): spawn one row above the window")
            }
        }
    }

    // MARK: - View toggle

    func testToggleClearsBorderLegendMarkersAndTouchControls() throws {
        let map = StreamedWorldMap(spawn: spawn)
        for size in catalogSizes {
            for touch in [false, true] {
                for view in StreamedWorldMapView.allCases {
                    for target in [44, 66] {
                        let label = "\(size) touch \(touch) \(view) target \(target)"
                        let items = componentItems(size: size, touch: touch, view: view, map: map,
                                                   character: CellPosition(x: 6_000, y: -9_000),
                                                   minimumTouchTarget: target)
                        let toggle = try XCTUnwrap(toggleRegion(items), label)
                        let screen = DisplayRect(x: 0, y: 0, width: size.width, height: size.height)
                        XCTAssertTrue(Self.encloses(screen, toggle), "\(label): \(toggle) on canvas")
                        let touchRegions = items.compactMap { item -> DisplayRect? in
                            if case .hitRegion(let rect, let tag) = item,
                               tag != .toggleWorldMapView, rect != screen { return rect }
                            return nil
                        }
                        XCTAssertEqual(touchRegions.isEmpty, !touch, label)
                        var others = touchRegions + legendRects(items)
                        others.append(try XCTUnwrap(borderRect(items), label))
                        others.append(try XCTUnwrap(characterMarker(items), label))
                        if let marker = spawnMarker(items) { others.append(marker) }
                        for other in others {
                            XCTAssertFalse(Self.intersects(toggle, other), "\(label): \(toggle) over \(other)")
                        }
                        if touch {
                            XCTAssertGreaterThanOrEqual(toggle.width, target, label)
                            XCTAssertGreaterThanOrEqual(toggle.height, target, label)
                        }
                    }
                }
            }
        }
    }

    func testToggleHitWinsAndMapElsewhereCloses() throws {
        let character = CellPosition(x: 8_192, y: -5_000)
        var map = StreamedWorldMap(spawn: spawn)
        map.reveal(FixtureViewport.CellRange(x: 8_000...8_400, y: -5_200 ... -4_800))
        for size in catalogSizes {
            for touch in [false, true] {
                for view in StreamedWorldMapView.allCases {
                    let label = "\(size) touch \(touch) \(view)"
                    let list = componentList(size: size, touch: touch, view: view, map: map, character: character)
                    let toggle = try XCTUnwrap(toggleRegion(list.items), label)
                    XCTAssertEqual(list.hitTest(x: toggle.x + toggle.width / 2, y: toggle.y + toggle.height / 2),
                                   .toggleWorldMapView, label)

                    let layout = try componentLayout(size: size, touch: touch, view: view,
                                                     map: map, character: character)
                    let terrain = try drawnCell(of: character, layout: layout)
                    XCTAssertTrue(exploredRuns(list.items, in: layout.mapRect)
                        .contains { Self.encloses($0, terrain) }, "\(label): explored terrain")
                    for point in [(terrain.x, terrain.y), (layout.mapRect.x, layout.mapRect.y),
                                  (layout.legendOrigin.x, layout.legendOrigin.y)] {
                        XCTAssertEqual(list.hitTest(x: point.0, y: point.1), .toggleWorldMap, "\(label) \(point)")
                    }
                    if !touch {
                        XCTAssertEqual(list.hitTest(x: 0, y: 0), .toggleWorldMap, label)
                    }
                }
            }
        }
    }

    func testSafeAreaInsetsKeepToggleAndMapInside() throws {
        let insets = HUDInsets(top: 0, left: 40, bottom: 20, right: 40)
        let map = StreamedWorldMap(spawn: spawn)
        for size in catalogSizes {
            for touch in [false, true] {
                for view in StreamedWorldMapView.allCases {
                    let label = "\(size) touch \(touch) \(view)"
                    let items = componentItems(size: size, touch: touch, view: view, map: map,
                                               character: spawn, safeAreaInsets: insets)
                    let inside = [try XCTUnwrap(borderRect(items), label), try XCTUnwrap(toggleRegion(items), label)]
                        + legendRects(items)
                    for rect in inside {
                        XCTAssertGreaterThanOrEqual(rect.x, insets.left, "\(label) \(rect)")
                        XCTAssertLessThanOrEqual(rect.x + rect.width, size.width - insets.right, "\(label) \(rect)")
                        XCTAssertLessThanOrEqual(rect.y + rect.height, size.height - insets.bottom, "\(label) \(rect)")
                    }
                }
            }
        }
    }

    func testLocalFallsBackToWorldWithoutToggleWhenTooSmall() {
        var map = StreamedWorldMap(spawn: spawn)
        map.reveal(StreamedWorldMap.worldCells)
        let size = (width: 140, height: 140)
        let list = componentList(size: size, touch: false, view: .local, map: map, character: spawn)
        XCTAssertNotNil(characterMarker(list.items))
        XCTAssertFalse(fills(list.items, color: StreamedWorldMapOverlay.exploredColor).isEmpty)
        XCTAssertNil(toggleRegion(list.items))
        XCTAssertEqual(list.hitTest(x: 70, y: 70), .toggleWorldMap)
    }

    /// A 110 px wide landscape space holds the local view with the toggle but
    /// not the world view with it, so neither view offers it.
    func testNoToggleWhereWorldViewCannotCarryItAndBothViewsDrawLocal() throws {
        let screen = DisplayRect(x: 0, y: 0, width: 142, height: 132)
        func layout(_ view: StreamedWorldMapView, toggleSide: Int?) -> StreamedWorldMapOverlay.Layout? {
            StreamedWorldMapOverlay.layout(view: view, fitRect: screen, center: spawn, toggleSide: toggleSide)
        }
        XCTAssertNotNil(layout(.local, toggleSide: 44))
        XCTAssertNil(layout(.world, toggleSide: 44))
        var map = StreamedWorldMap(spawn: spawn)
        map.reveal(StreamedWorldMap.worldCells)

        let drawn = StreamedWorldMapView.allCases.map { view in
            StreamedWorldMapOverlay.makeItems(map: map, screenRect: screen, character: spawn,
                                              view: view, toggleSide: 44)
        }

        XCTAssertEqual(drawn[0], drawn[1])
        XCTAssertNil(toggleRegion(drawn[0]))
        let local = try XCTUnwrap(layout(.local, toggleSide: nil))
        XCTAssertTrue(drawn[0].contains(.fillRect(rect: local.mapRect, color: StreamedWorldMapOverlay.fogColor)))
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

    func testBothViewsStayUnderItemBudget() throws {
        let fresh = StreamedWorldMap(spawn: spawn)
        var full = fresh
        full.reveal(StreamedWorldMap.worldCells)
        XCTAssertEqual(full.exploredCount, StreamedWorldMap.columns * StreamedWorldMap.rows)
        for size in catalogSizes + [(width: 1_600, height: 900)] {
            for touch in [false, true] {
                for view in StreamedWorldMapView.allCases {
                    let label = "\(size) touch \(touch) \(view)"
                    let layout = try componentLayout(size: size, touch: touch, view: view,
                                                     map: full, character: spawn)
                    // Every other drawn cell of every drawn row: the most runs.
                    var checkerboard = fresh
                    for row in 0..<layout.rows {
                        // The local window is one place, so it keeps its columns; the world view staggers them.
                        for column in stride(from: view == .local ? 0 : row % 2, to: layout.columns, by: 2) {
                            let x = (layout.originColumn + column * layout.step) * StreamedWorldMap.blockSize
                            let y = -1 - (layout.originRow + row * layout.step) * StreamedWorldMap.blockSize
                            checkerboard.reveal(FixtureViewport.CellRange(x: x...x, y: y...y))
                        }
                    }
                    for map in [full, checkerboard] {
                        let count = componentItems(size: size, touch: touch, view: view,
                                                   map: map, character: spawn).count
                        XCTAssertLessThanOrEqual(count, 33_000, label)
                    }
                    let items = componentItems(size: size, touch: touch, view: view,
                                               map: checkerboard, character: spawn)
                    let runs = exploredRuns(items, in: layout.mapRect).count
                    XCTAssertGreaterThanOrEqual(runs, layout.rows * (layout.columns / 2),
                                                "\(label): one run per drawn cell")
                    if view == .local, size.width == 1_600, !touch {
                        XCTAssertEqual(layout.columns, StreamedWorldMapOverlay.maxLocalColumns)
                        XCTAssertEqual(layout.rows, StreamedWorldMapOverlay.maxLocalRows)
                        XCTAssertEqual(runs, 128 * 192)
                    }
                    XCTAssertEqual(checkerboard.explored.capacity, fresh.explored.capacity, label)
                    XCTAssertLessThanOrEqual(checkerboard.retainedBytes, StreamedWorldMap.retainedByteCap, label)
                }
            }
        }
    }

    // MARK: - Helpers

    private func mapState(size: (width: Int, height: Int), touch: Bool, view: StreamedWorldMapView,
                          map: StreamedWorldMap, character: CellPosition?, minimumTouchTarget: Int,
                          safeAreaInsets: HUDInsets) -> DisplayListState {
        DisplayListState(
            version: "test", worldKind: .streamed, seed: 7, worldWidth: 16_384, worldHeight: 32_768,
            position: character, tick: 10, depth: 100, outcome: .playing,
            selectedMaterial: .sand, streamedWorldMap: map, worldMapOpen: true, streamedWorldMapView: view,
            touchControls: touch, minimumTouchTarget: minimumTouchTarget,
            viewportWidth: size.width, viewportHeight: size.height, safeAreaInsets: safeAreaInsets)
    }

    /// The HUD for an open streamed map: what the app draws.
    private func componentList(size: (width: Int, height: Int), touch: Bool, view: StreamedWorldMapView,
                               map: StreamedWorldMap, character: CellPosition?, minimumTouchTarget: Int = 44,
                               safeAreaInsets: HUDInsets = .zero) -> DisplayList {
        let state = mapState(size: size, touch: touch, view: view, map: map, character: character,
                             minimumTouchTarget: minimumTouchTarget, safeAreaInsets: safeAreaInsets)
        return standardHUDList(width: size.width, height: size.height, state: state)
    }

    private func componentItems(size: (width: Int, height: Int), touch: Bool, view: StreamedWorldMapView,
                                map: StreamedWorldMap, character: CellPosition?, minimumTouchTarget: Int = 44,
                                safeAreaInsets: HUDInsets = .zero) -> [DisplayItem] {
        componentList(size: size, touch: touch, view: view, map: map, character: character,
                      minimumTouchTarget: minimumTouchTarget, safeAreaInsets: safeAreaInsets).items
    }

    /// The layout behind `componentItems` for a view that fits.
    private func componentLayout(size: (width: Int, height: Int), touch: Bool, view: StreamedWorldMapView,
                                 map: StreamedWorldMap,
                                 character: CellPosition?) throws -> StreamedWorldMapOverlay.Layout {
        let state = mapState(size: size, touch: touch, view: view, map: map, character: character,
                             minimumTouchTarget: 44, safeAreaInsets: .zero)
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)
        let fit = WorldMapComponent.streamedMapFit(state: state, provider: provider,
                                                   width: size.width, height: size.height)
        return try XCTUnwrap(StreamedWorldMapOverlay.layout(
            view: view, fitRect: fit, center: character ?? map.spawn,
            toggleSide: TouchControlsComponent.buttonSide(state: state, provider: provider)))
    }

    private func overlay(map: StreamedWorldMap, size: (width: Int, height: Int), character: CellPosition?,
                         view: StreamedWorldMapView) throws
        -> (items: [DisplayItem], layout: StreamedWorldMapOverlay.Layout) {
        let screen = DisplayRect(x: 0, y: 0, width: size.width, height: size.height)
        let layout = try XCTUnwrap(StreamedWorldMapOverlay.layout(view: view, fitRect: screen,
                                                                 center: character ?? map.spawn, toggleSide: 44))
        return (StreamedWorldMapOverlay.makeItems(map: map, screenRect: screen, character: character,
                                                  view: view, toggleSide: 44), layout)
    }

    private func drawnCell(of cell: CellPosition, layout: StreamedWorldMapOverlay.Layout) throws -> DisplayRect {
        let held = try XCTUnwrap(layout.drawnCell(blockColumn: StreamedWorldMap.column(forWorldX: cell.x),
                                                  blockRow: StreamedWorldMap.row(forWorldY: cell.y)),
                                 "\(cell) outside the drawn window")
        return layout.cellRect(column: held.column, row: held.row)
    }

    /// The map's explored fills, without the legend swatch.
    private func exploredRuns(_ items: [DisplayItem], in mapRect: DisplayRect) -> [DisplayRect] {
        fills(items, color: StreamedWorldMapOverlay.exploredColor).filter { Self.encloses(mapRect, $0) }
    }

    /// The single view toggle's hit region, nil unless there is exactly one.
    private func toggleRegion(_ items: [DisplayItem]) -> DisplayRect? {
        let regions = items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, .toggleWorldMapView) = item { return rect }
            return nil
        }
        return regions.count == 1 ? regions.first : nil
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
        let labels = StreamedWorldMapOverlay.legendEntries.map(\.label)
        return items.compactMap { item -> DisplayRect? in
            switch item {
            case .text(let rect, let runs, _) where runs.contains { labels.contains($0.text) }: return rect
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
        StreamedWorldMap.visibleCells(center: center, columns: FixtureViewport.longEdgeCells, rows: 244, worldBounds: StreamedWorldMap.worldCells)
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

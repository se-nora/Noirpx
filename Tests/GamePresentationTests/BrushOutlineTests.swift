import XCTest
import SimulationCore
@testable import GamePresentation

/// The brush footprint outline: where it lands, when it is drawn and under what.
final class BrushOutlineTests: XCTestCase {
    private struct Grid {
        var drawableWidth: Double
        var drawableHeight: Double
        var viewWidth: Double
        var viewHeight: Double
        var center = CellPosition(x: 0, y: 0)
        var worldBounds: FixtureViewport.CellRange?

        var viewport: FixtureViewport {
            FixtureViewport(drawableWidth: drawableWidth, drawableHeight: drawableHeight, center: center)!
        }
        var canvas: HUDCanvas {
            HUDCanvas(destinationWidth: Int(viewport.width), destinationHeight: Int(viewport.height))!
        }
    }

    private let landscape = Grid(drawableWidth: 2686, drawableHeight: 1534, viewWidth: 1343, viewHeight: 767)
    private let portrait = Grid(drawableWidth: 1170, drawableHeight: 2532, viewWidth: 390, viewHeight: 844)

    private var grids: [Grid] {
        var scrolled = landscape
        scrolled.center = CellPosition(x: -1000, y: 37)
        scrolled.worldBounds = FixtureViewport.CellRange(x: -1100 ... -900, y: -40...120)
        return [landscape, portrait, scrolled]
    }

    private func rects(_ items: [DisplayItem], _ color: DisplayColor) -> [DisplayRect] {
        items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, let fill) = item, fill == color { return rect }
            return nil
        }
    }

    private func bounds(_ rects: [DisplayRect]) -> (x: Range<Int>, y: Range<Int>)? {
        guard let minX = rects.map(\.x).min(), let minY = rects.map(\.y).min(),
              let maxX = rects.map({ $0.x + $0.width }).max(),
              let maxY = rects.map({ $0.y + $0.height }).max() else { return nil }
        return (minX..<maxX, minY..<maxY)
    }

    private let tint: DisplayColor = .material(.sand)

    private func items(_ grid: Grid, center: CellPosition, radius: Int) -> [DisplayItem] {
        BrushOutline.items(center: center, radius: radius, tint: tint, viewCenter: grid.viewport.center,
                           columns: grid.viewport.columns, rows: grid.viewport.rows,
                           width: grid.canvas.width, height: grid.canvas.height)
    }

    // MARK: pointer mapping and geometry

    func testSampleRoundTripsWithFixtureViewport() {
        for grid in grids {
            let viewport = grid.viewport
            let canvas = grid.canvas
            var points: [(x: Double, y: Double)] = []
            for y in stride(from: 0.0, to: grid.viewHeight, by: 7.3) {
                for x in stride(from: 0.0, to: grid.viewWidth, by: 7.3) {
                    points.append((x, y))
                }
            }
            for y in [0, grid.viewHeight - 0.01] {
                for x in [0, grid.viewWidth - 0.01] { points.append((x, y)) }
            }
            var mapped = 0
            var outside = 0
            for point in points {
                let sample = BrushOutline.sample(
                    viewX: point.x, viewY: point.y, viewWidth: grid.viewWidth, viewHeight: grid.viewHeight,
                    drawableWidth: grid.drawableWidth, drawableHeight: grid.drawableHeight, viewport: viewport,
                    worldBounds: grid.worldBounds, canvasWidth: canvas.width, canvasHeight: canvas.height)
                var expected = viewport.cell(atX: point.x / grid.viewWidth * grid.drawableWidth,
                                             y: point.y / grid.viewHeight * grid.drawableHeight)
                if let cell = expected, let world = grid.worldBounds, !world.contains(cell) { expected = nil }
                XCTAssertEqual(sample?.pointerCell, expected, "\(point)")
                guard let sample else {
                    outside += 1
                    continue
                }
                mapped += 1
                let x = BrushOutline.canvasSpanX(cellX: sample.pointerCell.x, viewCenter: sample.viewCenter,
                                                 columns: sample.columns, width: canvas.width)
                let y = BrushOutline.canvasSpanY(cellY: sample.pointerCell.y, viewCenter: sample.viewCenter,
                                                 rows: sample.rows, height: canvas.height)
                XCTAssertTrue((x.lowerBound - 1...x.upperBound).contains(sample.canvasX), "\(point) \(x) \(sample)")
                XCTAssertTrue((y.lowerBound - 1...y.upperBound).contains(sample.canvasY), "\(point) \(y) \(sample)")
                XCTAssertTrue((0..<canvas.width).contains(sample.canvasX))
                XCTAssertTrue((0..<canvas.height).contains(sample.canvasY))
            }
            XCTAssertGreaterThan(mapped, 0)
            XCTAssertGreaterThan(outside, 0, "the letterbox or the world edge must be exercised")
        }
    }

    func testOutlineBoundsMatchFootprint() throws {
        for grid in [landscape, portrait] {
            let viewport = grid.viewport
            let canvas = grid.canvas
            let center = viewport.center
            for radius in [1, 24, BrushShape.maxRadius] {
                let drawn = try XCTUnwrap(bounds(rects(items(grid, center: center, radius: radius), tint)))
                func x(_ cell: Int) -> Range<Int> {
                    BrushOutline.canvasSpanX(cellX: cell, viewCenter: center,
                                             columns: viewport.columns, width: canvas.width)
                }
                func y(_ cell: Int) -> Range<Int> {
                    BrushOutline.canvasSpanY(cellY: cell, viewCenter: center,
                                             rows: viewport.rows, height: canvas.height)
                }
                let reach = radius - 1
                XCTAssertEqual(drawn.x, max(0, x(center.x - reach).lowerBound)
                               ..< min(canvas.width, x(center.x + reach).upperBound), "r\(radius)")
                XCTAssertEqual(drawn.y, max(0, y(center.y + reach).lowerBound)
                               ..< min(canvas.height, y(center.y - reach).upperBound), "r\(radius)")
            }

            let sample = try XCTUnwrap(BrushOutline.sample(
                viewX: grid.viewWidth * 0.3, viewY: grid.viewHeight * 0.6,
                viewWidth: grid.viewWidth, viewHeight: grid.viewHeight,
                drawableWidth: grid.drawableWidth, drawableHeight: grid.drawableHeight, viewport: viewport,
                worldBounds: nil, canvasWidth: canvas.width, canvasHeight: canvas.height))
            let dot = try XCTUnwrap(bounds(rects(items(grid, center: sample.pointerCell, radius: 1), tint)))
            XCTAssertTrue((dot.x.lowerBound - 1...dot.x.upperBound).contains(sample.canvasX), "\(dot) \(sample)")
            XCTAssertTrue((dot.y.lowerBound - 1...dot.y.upperBound).contains(sample.canvasY), "\(dot) \(sample)")
        }
    }

    /// At one canvas pixel per cell the tint pixels are the footprint's boundary
    /// cells: those with an orthogonal neighbor outside it.
    func testTintPixelsAreExactlyTheFootprintBoundary() {
        let size = 64
        let viewCenter = CellPosition(x: -40, y: -23)
        let center = CellPosition(x: -37, y: -25)
        for radius in [2, 6, 24] {
            var footprint: Set<[Int]> = []
            for row in BrushShape.strokeRows(from: center, to: center, radius: radius) {
                for x in row.x { footprint.insert([x, row.y]) }
            }
            let boundary = footprint.filter { cell in
                [(1, 0), (-1, 0), (0, 1), (0, -1)].contains {
                    !footprint.contains([cell[0] + $0.0, cell[1] + $0.1])
                }
            }
            // Canvas pixel of a cell, row 0 at the top.
            let expected = Set(boundary.map {
                [$0[0] - viewCenter.x + size / 2, viewCenter.y + size / 2 - 1 - $0[1]]
            })
            XCTAssertTrue(expected.allSatisfy { (0..<size).contains($0[0]) && (0..<size).contains($0[1]) },
                          "r\(radius) must be unclipped")

            var drawn: Set<[Int]> = []
            let list = BrushOutline.items(center: center, radius: radius, tint: tint, viewCenter: viewCenter,
                                          columns: size, rows: size, width: size, height: size)
            for rect in rects(list, tint) {
                for y in rect.y..<(rect.y + rect.height) {
                    for x in rect.x..<(rect.x + rect.width) { drawn.insert([x, y]) }
                }
            }
            XCTAssertFalse(expected.isEmpty)
            XCTAssertEqual(drawn.subtracting(expected), [], "r\(radius) extra pixels")
            XCTAssertEqual(expected.subtracting(drawn), [], "r\(radius) gaps")
        }
    }

    func testOutlineFollowsCurrentViewCenter() throws {
        let cell = CellPosition(x: 5, y: -3)
        func drawn(viewCenter: CellPosition) throws -> (x: Range<Int>, y: Range<Int>) {
            let list = BrushOutline.items(center: cell, radius: 8, tint: tint, viewCenter: viewCenter,
                                          columns: 200, rows: 112, width: 200, height: 112)
            return try XCTUnwrap(bounds(rects(list, tint)))
        }
        let before = try drawn(viewCenter: CellPosition(x: 0, y: 0))
        let after = try drawn(viewCenter: CellPosition(x: 10, y: -4))
        XCTAssertEqual(after.x.lowerBound, before.x.lowerBound - 10)
        XCTAssertEqual(after.y.lowerBound, before.y.lowerBound - 4)
        XCTAssertEqual(after.x.count, before.x.count)
        XCTAssertEqual(after.y.count, before.y.count)
    }

    func testLargeRadiusClipsNotSkips() throws {
        let list = BrushOutline.items(center: CellPosition(x: -95, y: 50), radius: BrushShape.maxRadius, tint: tint,
                                      viewCenter: CellPosition(x: 0, y: 0), columns: 200, rows: 112,
                                      width: 200, height: 112)
        let all = rects(list, tint) + rects(list, BrushOutline.edgeColor)
        XCTAssertEqual(all.count, list.count)
        for rect in all {
            XCTAssertTrue(rect.x >= 0 && rect.y >= 0 && rect.width > 0 && rect.height > 0
                          && rect.x + rect.width <= 200 && rect.y + rect.height <= 112, "\(rect)")
        }
        let drawn = try XCTUnwrap(bounds(rects(list, tint)))
        XCTAssertEqual(drawn.y, 0..<112)
    }

    /// A HUD canvas is at least 450 pixels tall unless the drawable is lower
    /// than that, so only a tiny drawable has fewer canvas pixels than cells.
    func testRadiusOneVisibleBelowOnePixelPerCell() {
        let tiny = Grid(drawableWidth: 195, drawableHeight: 422, viewWidth: 195, viewHeight: 422)
        let viewport = tiny.viewport
        XCTAssertLessThan(tiny.canvas.width, viewport.columns)
        XCTAssertLessThan(tiny.canvas.height, viewport.rows)
        func draws(column: Int, row: Int) -> Bool {
            let cell = CellPosition(x: viewport.center.x + column - viewport.columns / 2,
                                    y: viewport.center.y + viewport.rows / 2 - 1 - row)
            return rects(items(tiny, center: cell, radius: 1), tint)
                .contains { $0.width > 0 && $0.height > 0 }
        }
        for column in 0..<viewport.columns {
            XCTAssertTrue(draws(column: column, row: viewport.rows / 2), "column \(column)")
        }
        for row in 0..<viewport.rows {
            XCTAssertTrue(draws(column: viewport.columns / 2, row: row), "row \(row)")
        }
    }

    // MARK: visibility and order

    private func pointer(canvasX: Int = 400, canvasY: Int = 220) -> BrushPointer {
        BrushPointer(BrushPointerSample(pointerCell: CellPosition(x: 0, y: 0), canvasX: canvasX, canvasY: canvasY,
                                        viewCenter: CellPosition(x: 0, y: 0), columns: FixtureViewport.longEdgeCells, rows: 240),
                     paintHeld: false, paintCell: nil, hoverPreview: true)
    }

    private func state(pointer: BrushPointer?, outcome: DisplayOutcome? = nil, pickerOpen: Bool = false,
                       worldMapOpen: Bool = false, pauseOpen: Bool = false, titleScreen: Bool = false,
                       sandboxPlayback: SandboxPlaybackDisplay? = nil) -> DisplayListState {
        DisplayListState(version: "0.0.0", worldKind: .cave, seed: 1, worldWidth: 1024, worldHeight: 512,
                         position: CellPosition(x: 0, y: 0), tick: 0, outcome: outcome,
                         selectedMaterial: .sand, brushRadius: 12, discoveredMaterials: [.sand, .water],
                         worldMapOpen: worldMapOpen, materialPickerOpen: pickerOpen, pauseOpen: pauseOpen,
                         titleScreen: titleScreen, viewportWidth: 800, viewportHeight: 450,
                         sandboxPlayback: sandboxPlayback, brushPointer: pointer)
    }

    private func list(_ state: DisplayListState) -> DisplayList {
        var ui = GameUI.standard(canvas: HUDCanvas(destinationWidth: 800, destinationHeight: 450)!)
        return ui.displayList(state: state)
    }

    private func outline(_ state: DisplayListState) -> [DisplayRect] {
        rects(list(state).items, BrushOutline.edgeColor)
    }

    func testShownWhilePlaying() {
        XCTAssertFalse(outline(state(pointer: pointer())).isEmpty)
    }

    func testHiddenWhenThereIsNoPointer() {
        XCTAssertTrue(outline(state(pointer: nil)).isEmpty)
    }

    func testHiddenWhenThePointerIsOverAHudPanel() throws {
        let swatch = try XCTUnwrap(list(state(pointer: nil, pickerOpen: true)).items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, .selectMaterial) = item { return rect }
            return nil
        }.first)
        let over = pointer(canvasX: swatch.x + swatch.width / 2, canvasY: swatch.y + swatch.height / 2)
        XCTAssertTrue(outline(state(pointer: over, pickerOpen: true)).isEmpty)
        XCTAssertFalse(outline(state(pointer: over)).isEmpty, "the same point over the world")
    }

    func testHiddenWhenTheWorldIsNotInPlay() {
        let hidden: [(String, DisplayListState)] = [
            ("world map", state(pointer: pointer(), worldMapOpen: true)),
            ("pause", state(pointer: pointer(), pauseOpen: true)),
            ("death", state(pointer: pointer(), outcome: .died)),
            ("sandbox playback", state(pointer: pointer(),
                                       sandboxPlayback: SandboxPlaybackDisplay(title: "Scenario"))),
            ("title screen", state(pointer: pointer(), titleScreen: true))
        ]
        for (name, hiddenState) in hidden {
            XCTAssertTrue(outline(hiddenState).isEmpty, name)
        }
    }

    func testOutlinePrecedesHUDPanels() {
        let shown = state(pointer: pointer(), pickerOpen: true)
        let expected = BrushOutline.items(
            center: CellPosition(x: 0, y: 0), radius: 12, tint: BrushOutline.tint(selectedMaterial: .sand,
                                                                                  explosion: false),
            viewCenter: CellPosition(x: 0, y: 0), columns: FixtureViewport.longEdgeCells, rows: 240, width: 800, height: 450)
        XCTAssertFalse(expected.isEmpty)
        let drawn = list(shown).items
        XCTAssertEqual(Array(drawn.prefix(expected.count)), expected)
        XCTAssertEqual(Array(drawn.dropFirst(expected.count)), list(state(pointer: nil, pickerOpen: true)).items)
    }

    func testTintsDifferAndHaveDarkEdge() {
        let tints = [BrushOutline.tint(selectedMaterial: .sand, explosion: false),
                     BrushOutline.tint(selectedMaterial: .water, explosion: false),
                     BrushOutline.tint(selectedMaterial: .empty, explosion: false),
                     BrushOutline.tint(selectedMaterial: .sand, explosion: true)]
        for (index, color) in tints.enumerated() {
            XCTAssertFalse(tints.dropFirst(index + 1).contains(color), "\(color)")
            XCTAssertNotEqual(color, BrushOutline.edgeColor)
            let drawn = BrushOutline.items(center: CellPosition(x: 0, y: 0), radius: 6, tint: color,
                                           viewCenter: CellPosition(x: 0, y: 0), columns: 200, rows: 112,
                                           width: 200, height: 112)
            let edges = rects(drawn, BrushOutline.edgeColor)
            let lines = rects(drawn, color)
            XCTAssertFalse(lines.isEmpty)
            XCTAssertEqual(Array(drawn.prefix(edges.count)), Array(drawn.filter {
                if case .fillRect(_, let fill) = $0 { return fill == BrushOutline.edgeColor }
                return false
            }), "every edge is under every tint line")
            for line in lines {
                XCTAssertTrue(edges.contains {
                    $0.contains(x: line.x - 1, y: line.y - 1)
                        && $0.contains(x: line.x + line.width, y: line.y + line.height)
                }, "\(line) has no dark surround")
            }
        }
    }

    func testCenterChoice() {
        let held = CellPosition(x: 1, y: 2)
        let hovered = CellPosition(x: 3, y: 4)
        XCTAssertEqual(BrushOutline.center(paintHeld: true, paintCell: held, pointerCell: hovered,
                                           hoverPreview: true), held)
        XCTAssertEqual(BrushOutline.center(paintHeld: false, paintCell: nil, pointerCell: hovered,
                                           hoverPreview: true), hovered)
        XCTAssertNil(BrushOutline.center(paintHeld: false, paintCell: nil, pointerCell: hovered,
                                         hoverPreview: false))
        XCTAssertEqual(BrushOutline.center(paintHeld: true, paintCell: held, pointerCell: held,
                                           hoverPreview: false), held)
    }
}

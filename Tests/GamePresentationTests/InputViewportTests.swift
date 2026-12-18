import XCTest
import GamePresentation
import SimulationCore

final class InputViewportTests: XCTestCase {

    /// Helper to construct a square viewport centered at (0, 0) with no world bounds.
    private func makeViewport(drawableSize: Double = 512, center: CellPosition = .init(x: 0, y: 0)) -> FixtureViewport {
        try! XCTUnwrap(FixtureViewport(
            drawableWidth: drawableSize,
            drawableHeight: drawableSize,
            center: center,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
    }

    /// View-space origin maps to viewport center cell.
    /// FixtureViewport.cell uses y = center.y + rows/2 - 1 - row, so center
    /// maps to center.y - 1 (row 253 of 509).
    func testCenterMapping() {
        let viewport = makeViewport(drawableSize: 512, center: .init(x: 10, y: -5))
        let cell = InputViewport.cell(
            viewport: viewport,
            worldBounds: nil,
            viewX: 256, viewY: 256,
            viewWidth: 512, viewHeight: 512,
            drawableWidth: 512, drawableHeight: 512
        )
        XCTAssertEqual(cell, .init(x: 10, y: -6))
    }

    /// Off-center view-space point maps to correct offset cell.
    func testOffsetMapping() {
        let viewport = makeViewport(drawableSize: 512, center: .init(x: 0, y: 0))
        // Move right by ~1 cell (512/509 of drawable width)
        let cell = InputViewport.cell(
            viewport: viewport,
            worldBounds: nil,
            viewX: 256 + 512.0 / 509.0, viewY: 256,
            viewWidth: 512, viewHeight: 512,
            drawableWidth: 512, drawableHeight: 512
        )
        XCTAssertEqual(cell, .init(x: 1, y: -1))
    }

    /// Letterboxing (non-square drawable): left margin returns nil.
    func testLetterboxingReturnsNil() {
        // Wide drawable: 1024x512, viewport starts at x=1 (letterbox ~0.5px each side)
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 1024,
            drawableHeight: 512,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        // Click at x=0 in left letterbox margin (viewport starts at x≈1)
        let cell = InputViewport.cell(
            viewport: viewport,
            worldBounds: nil,
            viewX: 0, viewY: 256,
            viewWidth: 1024, viewHeight: 512,
            drawableWidth: 1024, drawableHeight: 512
        )
        XCTAssertNil(cell, "Letterbox margin should return nil")
    }

    /// Points outside view bounds return nil.
    func testOutOfViewBoundsReturnsNil() {
        let viewport = makeViewport(drawableSize: 512)
        let cell = InputViewport.cell(
            viewport: viewport,
            worldBounds: nil,
            viewX: -10, viewY: 256,
            viewWidth: 512, viewHeight: 512,
            drawableWidth: 512, drawableHeight: 512
        )
        XCTAssertNil(cell)
    }

    /// Zero view dimensions return nil (guard).
    func testZeroViewDimensionsReturnsNil() {
        let viewport = makeViewport(drawableSize: 512)
        let cell = InputViewport.cell(
            viewport: viewport,
            worldBounds: nil,
            viewX: 0, viewY: 0,
            viewWidth: 0, viewHeight: 512,
            drawableWidth: 512, drawableHeight: 512
        )
        XCTAssertNil(cell)
    }

    /// World bounds clamping rejects cells outside bounds.
    func testWorldBoundsClamping() {
        let viewport = makeViewport(drawableSize: 512, center: .init(x: 0, y: 0))
        let bounds = FixtureViewport.CellRange(x: -10...10, y: -10...10)
        // Map to cell (15, 0) which is outside bounds
        let cell = InputViewport.cell(
            viewport: viewport,
            worldBounds: bounds,
            viewX: 256 + 15 * 512.0 / 509.0, viewY: 256,
            viewWidth: 512, viewHeight: 512,
            drawableWidth: 512, drawableHeight: 512
        )
        XCTAssertNil(cell, "Cell outside worldBounds should return nil")
    }

    /// World bounds allows cells inside bounds.
    /// Note: FixtureViewport.cell maps center view-space Y to center.y - 1
    func testWorldBoundsAllowsInside() {
        let viewport = makeViewport(drawableSize: 512, center: .init(x: 0, y: 0))
        let bounds = FixtureViewport.CellRange(x: -10...10, y: -10...10)
        // Map to cell (5, -1) which is inside bounds (center Y maps to -1)
        let cell = InputViewport.cell(
            viewport: viewport,
            worldBounds: bounds,
            viewX: 256 + 5 * 512.0 / 509.0, viewY: 256,
            viewWidth: 512, viewHeight: 512,
            drawableWidth: 512, drawableHeight: 512
        )
        XCTAssertEqual(cell, .init(x: 5, y: -1))
    }

    func testRetinaInputMapsToClampedWorldEdge() {
        let bounds = FixtureViewport.CellRange(x: -512...511, y: -256...255)
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 1159,
            drawableHeight: 697,
            center: .init(x: -500, y: 234),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: bounds
        ))

        XCTAssertEqual(viewport.center.x, -258)

        let leftEdgeCell = InputViewport.cell(
            viewport: viewport,
            worldBounds: bounds,
            viewX: 0,
            viewY: 174.25,
            viewWidth: 579.5,
            viewHeight: 348.5,
            drawableWidth: 1159,
            drawableHeight: 697
        )
        let nextCell = InputViewport.cell(
            viewport: viewport,
            worldBounds: bounds,
            viewX: 1.2,
            viewY: 174.25,
            viewWidth: 579.5,
            viewHeight: 348.5,
            drawableWidth: 1159,
            drawableHeight: 697
        )

        XCTAssertEqual(leftEdgeCell?.x, -512)
        XCTAssertEqual(nextCell?.x, -511)
    }

    // MARK: - Safe-area insets

    private static let caveBounds = FixtureViewport.CellRange(x: 0...511, y: 0...511)

    /// Drawable pixel at the center of `cell` in `viewport`.
    private func pixelCenter(of cell: CellPosition, in viewport: FixtureViewport) -> (x: Double, y: Double) {
        let column = cell.x - viewport.center.x + viewport.columns / 2
        let row = viewport.center.y + viewport.rows / 2 - 1 - cell.y
        return (viewport.x + (Double(column) + 0.5) * viewport.scale,
                viewport.y + (Double(row) + 0.5) * viewport.scale)
    }

    /// 1018×574 drawable in a 509×287 point view with a 56 px title bar:
    /// the camera sits 28 rows above the cave's top edge, and the centers of
    /// the world cells along that edge map back to themselves.
    func testTopInsetRoundTripPixelCellCenter() throws {
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1018,
            drawableHeight: 574,
            center: .init(x: 255, y: 10_000),
            worldBounds: Self.caveBounds,
            safeAreaInsets: FixtureViewport.Insets(top: 56)
        ))
        XCTAssertEqual(viewport.visibleCellRange.y.upperBound, 511 + 28)

        let topRowCenter = pixelCenter(of: .init(x: 255, y: 511), in: viewport)
        XCTAssertEqual(topRowCenter.y, 57, accuracy: 1e-9)

        for cellY in 500...511 {
            for cellX in [1, 255, 509] {
                let expected = CellPosition(x: cellX, y: cellY)
                let pixel = pixelCenter(of: expected, in: viewport)
                let cell = InputViewport.cell(
                    viewport: viewport,
                    worldBounds: Self.caveBounds,
                    viewX: pixel.x / 2, viewY: pixel.y / 2,
                    viewWidth: 509, viewHeight: 287,
                    drawableWidth: 1018, drawableHeight: 574
                )
                XCTAssertEqual(cell, expected)
            }
        }
    }

    /// Letterboxed drawables (vertical margin at 2560×1600, horizontal at
    /// 100×47): pixel → cell → cell-center pixel gives the same cell.
    func testLetterboxedInsetRoundTrip() throws {
        let cases: [(width: Double, height: Double, longEdgeCells: Int, center: CellPosition,
                     insets: FixtureViewport.Insets, bounds: FixtureViewport.CellRange)] = [
            (2560, 1600, 509, .init(x: 255, y: 10_000), .init(top: 56), Self.caveBounds),
            (100, 47, 10, .init(x: -10_000, y: 50), .init(left: 13),
             FixtureViewport.CellRange(x: 0...99, y: 0...99))
        ]
        for testCase in cases {
            let viewport = try XCTUnwrap(FixtureViewport(
                drawableWidth: testCase.width,
                drawableHeight: testCase.height,
                center: testCase.center,
                longEdgeCells: testCase.longEdgeCells,
                worldBounds: testCase.bounds,
                safeAreaInsets: testCase.insets
            ))
            var mapped = 0
            for stepY in 0..<40 {
                for stepX in 0..<40 {
                    let pixelX = (Double(stepX) + 0.37) / 40 * testCase.width
                    let pixelY = (Double(stepY) + 0.37) / 40 * testCase.height
                    guard let cell = InputViewport.cell(
                        viewport: viewport,
                        worldBounds: testCase.bounds,
                        viewX: pixelX / 2, viewY: pixelY / 2,
                        viewWidth: testCase.width / 2, viewHeight: testCase.height / 2,
                        drawableWidth: testCase.width, drawableHeight: testCase.height
                    ) else { continue }
                    let center = pixelCenter(of: cell, in: viewport)
                    let roundTrip = InputViewport.cell(
                        viewport: viewport,
                        worldBounds: testCase.bounds,
                        viewX: center.x / 2, viewY: center.y / 2,
                        viewWidth: testCase.width / 2, viewHeight: testCase.height / 2,
                        drawableWidth: testCase.width, drawableHeight: testCase.height
                    )
                    XCTAssertEqual(roundTrip, cell, "pixel (\(pixelX), \(pixelY)) in \(testCase.width)×\(testCase.height)")
                    mapped += 1
                }
            }
            XCTAssertGreaterThan(mapped, 1000, "\(testCase.width)×\(testCase.height)")
        }
    }

    /// The rows the title bar covers show the band above the world: with
    /// world bounds they give `nil`, as does the letterbox above them.
    func testBandAboveWorldReturnsNil() throws {
        // 1018×574, top 56 px → 28 rows of band, no letterbox.
        let retina = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1018,
            drawableHeight: 574,
            center: .init(x: 255, y: 10_000),
            worldBounds: Self.caveBounds,
            safeAreaInsets: FixtureViewport.Insets(top: 56)
        ))
        for row in 0..<28 {
            let pixelY = (Double(row) + 0.5) * retina.scale
            func cell(_ bounds: FixtureViewport.CellRange?) -> CellPosition? {
                InputViewport.cell(
                    viewport: retina,
                    worldBounds: bounds,
                    viewX: 509, viewY: pixelY,
                    viewWidth: 1018, viewHeight: 574,
                    drawableWidth: 1018, drawableHeight: 574
                )
            }
            XCTAssertNil(cell(Self.caveBounds), "band row \(row)")
            XCTAssertEqual(cell(nil)?.y, 511 + 28 - row, "band row \(row) without world bounds")
        }
        XCTAssertEqual(InputViewport.cell(
            viewport: retina,
            worldBounds: Self.caveBounds,
            viewX: 509, viewY: 56.5,
            viewWidth: 1018, viewHeight: 574,
            drawableWidth: 1018, drawableHeight: 574
        ), CellPosition(x: 255, y: 511))

        // 100×53 at long edge 10, top 20 px: 1.5 px letterbox, then 2 band rows of 10 px.
        let bounds = FixtureViewport.CellRange(x: 0...99, y: 0...99)
        let small = try XCTUnwrap(FixtureViewport(
            drawableWidth: 100,
            drawableHeight: 53,
            center: .init(x: 50, y: 10_000),
            longEdgeCells: 10,
            worldBounds: bounds,
            safeAreaInsets: FixtureViewport.Insets(top: 20)
        ))
        for pixelY in [0.75, 6.5, 16.5] {
            XCTAssertNil(InputViewport.cell(
                viewport: small,
                worldBounds: bounds,
                viewX: 50, viewY: pixelY,
                viewWidth: 100, viewHeight: 53,
                drawableWidth: 100, drawableHeight: 53
            ), "pixel y \(pixelY)")
        }
        XCTAssertEqual(InputViewport.cell(
            viewport: small,
            worldBounds: bounds,
            viewX: 50, viewY: 26.5,
            viewWidth: 100, viewHeight: 53,
            drawableWidth: 100, drawableHeight: 53
        )?.y, 99)
    }
}
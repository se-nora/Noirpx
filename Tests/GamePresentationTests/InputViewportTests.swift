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
}
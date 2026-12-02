import XCTest
import GamePresentation
import SimulationCore

final class FixtureViewportTests: XCTestCase {

    /// Retina drawable (1018×574) → 509×287 cells at scale 2.0.
    func testRetinaScale() {
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 1018,
            drawableHeight: 574,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        XCTAssertEqual(viewport.columns, FixtureViewport.longEdgeCells, "columns should be longEdgeCells")
        XCTAssertEqual(viewport.rows, 287)
        XCTAssertEqual(viewport.width, 1018)
        XCTAssertEqual(viewport.height, 574)
        XCTAssertEqual(viewport.scale, 2.0, accuracy: 0.001)
    }

    /// Non-Retina drawable (509×287) → 509×287 cells at scale 1.0.
    func testNonRetinaScale() {
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 509,
            drawableHeight: 287,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        XCTAssertEqual(viewport.columns, FixtureViewport.longEdgeCells)
        XCTAssertEqual(viewport.rows, 287)
        XCTAssertEqual(viewport.width, 509)
        XCTAssertEqual(viewport.height, 287)
        XCTAssertEqual(viewport.scale, 1.0, accuracy: 0.001)
    }

    /// Fractional scale (764×431) → ~1.5×.
    func testFractionalScale() {
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 764,
            drawableHeight: 431,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        XCTAssertEqual(viewport.columns, FixtureViewport.longEdgeCells)
        XCTAssertEqual(viewport.rows, 287)
        XCTAssertEqual(viewport.scale, 1.5, accuracy: 0.001)
    }

    /// longEdgeCells capped: drawable smaller than long edge → still longEdgeCells columns.
    func testSmallDrawableKeepsLongEdgeCells() {
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 100,
            drawableHeight: 100,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        XCTAssertEqual(viewport.columns, FixtureViewport.longEdgeCells)
        XCTAssertEqual(viewport.rows, FixtureViewport.longEdgeCells)
        XCTAssertEqual(viewport.scale, 100.0 / Double(FixtureViewport.longEdgeCells), accuracy: 0.001)
    }
}

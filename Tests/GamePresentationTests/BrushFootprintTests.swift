import XCTest
@testable import GamePresentation
import SimulationCore

/// Tests for `BrushFootprint`: deterministic, centered, sorted, clipped, deduped.
/// Radius 1 must equal the previous single-cell paint (just the center).
final class BrushFootprintTests: XCTestCase {

    // MARK: - Shape

    func testRadiusOneIsCenterOnly() {
        let center = CellPosition(x: 10, y: 10)
        let cells = BrushFootprint.cells(center: center, radius: 1)
        XCTAssertEqual(cells, [center], "radius 1 must be exactly the center cell")
    }

    func testRadiusTwoIsThreeByThree() {
        let center = CellPosition(x: 0, y: 0)
        let cells = BrushFootprint.cells(center: center, radius: 2)
        let expected: [CellPosition] = [
            .init(x: -1, y: -1), .init(x: 0, y: -1), .init(x: 1, y: -1),
            .init(x: -1, y: 0),  .init(x: 0, y: 0),  .init(x: 1, y: 0),
            .init(x: -1, y: 1),  .init(x: 0, y: 1),  .init(x: 1, y: 1),
        ]
        XCTAssertEqual(cells, expected, "radius 2 (circle < 2) must cover the 3x3 block, sorted by (y, x)")
    }

    func testRadiusThreeCoversFiveByFive() {
        let center = CellPosition(x: 0, y: 0)
        let cells = BrushFootprint.cells(center: center, radius: 3)
        XCTAssertEqual(cells.count, 25, "radius 3 (Chebyshev < 3) covers 5x5 = 25 cells")
    }

    func testRadiusFourCoversSevenBySeven() {
        let center = CellPosition(x: 0, y: 0)
        let cells = BrushFootprint.cells(center: center, radius: 4)
        XCTAssertEqual(cells.count, 49, "radius 4 (Chebyshev < 4) covers 7x7 = 49 cells")
    }

    // MARK: - Sorting

    func testCellsAreSortedByYThenX() {
        let center = CellPosition(x: 0, y: 0)
        let cells = BrushFootprint.cells(center: center, radius: 3)
        for i in 1..<cells.count {
            let prev = cells[i - 1], curr = cells[i]
            XCTAssertTrue(prev.y < curr.y || (prev.y == curr.y && prev.x < curr.x),
                          "cells must be sorted by (y, x): \(prev) before \(curr)")
        }
    }

    // MARK: - Clipping at world bounds

    func testCellsAreClippedToCoordinateBounds() {
        let center = CellPosition(x: Simulation.coordinateBounds.upperBound, y: 0)
        let cells = BrushFootprint.cells(center: center, radius: 3)
        let lo = Simulation.coordinateBounds.lowerBound
        let hi = Simulation.coordinateBounds.upperBound
        for cell in cells {
            XCTAssertGreaterThanOrEqual(cell.x, lo, "clipped cell must stay within bounds: \(cell)")
            XCTAssertLessThanOrEqual(cell.x, hi, "clipped cell must stay within bounds: \(cell)")
        }
        // The center itself must always survive.
        XCTAssertTrue(cells.contains(center), "center cell must survive clipping")
    }

    // MARK: - Deduplication

    func testNoDuplicateCells() {
        let center = CellPosition(x: 0, y: 0)
        let cells = BrushFootprint.cells(center: center, radius: 5)
        XCTAssertEqual(Set(cells).count, cells.count, "footprint must not contain duplicates")
    }

    // MARK: - Radius clamping

    func testRadiusZeroTreatedAsOne() {
        let center = CellPosition(x: 5, y: 5)
        XCTAssertEqual(BrushFootprint.cells(center: center, radius: 0), [center])
    }
}

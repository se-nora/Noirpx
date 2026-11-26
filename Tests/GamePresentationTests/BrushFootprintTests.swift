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

    func testRadiusFourCoversEuclideanCircle() {
        let center = CellPosition(x: 0, y: 0)
        let cells = BrushFootprint.cells(center: center, radius: 4)
        // Euclidean distance < 4: dx*dx + dy*dy < 16
        // (0,0): 0 < 16 (1)
        // (±1,0),(0,±1): 1 < 16 (4)
        // (±2,0),(0,±2): 4 < 16 (4)
        // (±1,±1): 2 < 16 (4)
        // (±2,±1),(±1,±2): 5 < 16 (8)
        // (±2,±2): 8 < 16 (4)
        // (±3,0),(0,±3): 9 < 16 (4)
        // (±3,±1),(±1,±3): 10 < 16 (8)
        // (±3,±2),(±2,±3): 13 < 16 (8)
        // Total: 1+4+4+4+8+4+4+8+8 = 45
        XCTAssertEqual(cells.count, 45, "radius 4 (Euclidean < 4) covers 45 cells")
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

    // MARK: - Active chunks clipping

    func testActiveChunksClippingExcludesOutsideCells() {
        // Chunk size is 64, so chunk (0,0) covers cells (0..63, 0..63)
        // A 3x3 footprint centered at (0,0) covers cells (-1..1, -1..1)
        // Only cells (0,0), (1,0), (0,1), (1,1) are in chunk (0,0)
        let center = CellPosition(x: 0, y: 0)
        let activeChunks = ChunkRegion(x: 0...0, y: 0...0)
        let cells = BrushFootprint.cells(center: center, radius: 2, activeChunks: activeChunks)
        XCTAssertEqual(cells.count, 4, "only 4 cells should be in chunk (0,0)")
        // Verify the expected cells are present
        let expectedCells: Set<CellPosition> = [
            CellPosition(x: 0, y: 0), CellPosition(x: 1, y: 0),
            CellPosition(x: 0, y: 1), CellPosition(x: 1, y: 1)
        ]
        XCTAssertEqual(Set(cells), expectedCells, "cells in chunk (0,0) should be (0,0), (1,0), (0,1), (1,1)")
    }

    func testActiveChunksClippingExcludesCellsOutsideRegion() {
        // Chunk size is 64, so chunk (0,0) covers cells (0..63, 0..63)
        // Center at (62, 0) with radius 2 covers cells x=61..63, y=-1..1 (3x3 = 9 cells)
        // y=-1 is in chunk y=-1 (excluded), y=0 and y=1 are in chunk y=0 (included)
        // x=61,62,63 are all in chunk x=0 (included)
        let center = CellPosition(x: 62, y: 0)
        let activeChunks = ChunkRegion(x: 0...0, y: 0...0) // only chunk (0,0)
        let cells = BrushFootprint.cells(center: center, radius: 2, activeChunks: activeChunks)
        let expectedCells: Set<CellPosition> = [
            CellPosition(x: 61, y: 0), CellPosition(x: 62, y: 0), CellPosition(x: 63, y: 0),
            CellPosition(x: 61, y: 1), CellPosition(x: 62, y: 1), CellPosition(x: 63, y: 1)
        ]
        XCTAssertEqual(Set(cells), expectedCells, "only cells in chunk (0,0) survive")
        XCTAssertEqual(cells.count, 6, "6 cells should survive activeChunks clipping")
    }

    func testActiveChunksEmptyRegionReturnsEmpty() {
        let center = CellPosition(x: 0, y: 0)
        // Use a chunk region far away from center to test empty result
        let activeChunks = ChunkRegion(x: 100...100, y: 100...100)
        let cells = BrushFootprint.cells(center: center, radius: 2, activeChunks: activeChunks)
        XCTAssertTrue(cells.isEmpty, "activeChunks far from center should return empty footprint")
    }

    func testActiveChunksNilBehavesLikeNoClipping() {
        let center = CellPosition(x: 0, y: 0)
        let cellsWithNil = BrushFootprint.cells(center: center, radius: 2, activeChunks: nil)
        let cellsWithout = BrushFootprint.cells(center: center, radius: 2)
        XCTAssertEqual(cellsWithNil, cellsWithout, "nil activeChunks should behave like no clipping")
    }

    func testActiveChunksRadiusOneEquivalence() {
        // Radius 1 should still return only center, regardless of activeChunks
        // as long as center is in activeChunks
        let center = CellPosition(x: 0, y: 0)
        let activeChunks = ChunkRegion(x: 0...0, y: 0...0)
        let cells = BrushFootprint.cells(center: center, radius: 1, activeChunks: activeChunks)
        XCTAssertEqual(cells, [center], "radius 1 with activeChunks must equal center only")
    }

    // MARK: - Negative coordinates

    /// Floor-division chunk mapping must match SimulationGrid.locate for negative cells.
    /// Cell (-1, 0) maps to chunk (-1, 0), not chunk (0, 0).
    func testNegativeCoordinateChunkMapping() {
        let center = CellPosition(x: -1, y: -1)
        let activeChunks = ChunkRegion(x: -1 ... -1, y: -1 ... -1)
        let cells = BrushFootprint.cells(center: center, radius: 1, activeChunks: activeChunks)
        XCTAssertEqual(cells, [center], "negative center cell maps to its own chunk and survives")
    }

    /// Cells in a negative chunk should be excluded by activeChunks clipping.
    func testActiveChunksClipsNegativeCoordinates() {
        let center = CellPosition(x: -1, y: 0)
        let activeChunks = ChunkRegion(x: 0 ... 0, y: 0 ... 0) // chunk (0,0) only
        let cells = BrushFootprint.cells(center: center, radius: 1, activeChunks: activeChunks)
        XCTAssertTrue(cells.isEmpty, "negative center cell with positive-only activeChunks yields empty")
    }
}

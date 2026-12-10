import XCTest
import GamePresentation
import SimulationCore

/// `BrushShape` against a cell-by-cell union of disks, and against the
/// `FixtureStroke` the paint tool used for small brushes.
final class BrushShapeTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    /// Cells with `dx*dx + dy*dy < radius*radius` around any of `centers`,
    /// inside the coordinate bounds.
    private func diskUnion(centers: [CellPosition], radius: Int) -> Set<CellPosition> {
        var cells: Set<CellPosition> = []
        for center in centers {
            for dy in -radius...radius {
                for dx in -radius...radius where dx * dx + dy * dy < radius * radius {
                    let x = center.x + dx
                    let y = center.y + dy
                    guard Simulation.coordinateBounds.contains(x),
                          Simulation.coordinateBounds.contains(y) else { continue }
                    cells.insert(p(x, y))
                }
            }
        }
        return cells
    }

    /// The cells of the line from `start` to `end`, `start` included.
    private func line(from start: CellPosition, to end: CellPosition) -> [CellPosition] {
        [start] + FixtureStroke.cells(from: start, to: end, radius: 1)
    }

    private func cells(_ rows: [BrushRow]) -> Set<CellPosition> {
        var cells: Set<CellPosition> = []
        for row in rows {
            for x in row.x {
                cells.insert(p(x, row.y))
            }
        }
        return cells
    }

    private func randomStrokes(count: Int, seed: UInt64) -> [(CellPosition, CellPosition)] {
        var random = SplitMix64(seed: seed)
        func coordinate() -> Int { Int(random.next() % 61) - 30 }
        return (0..<count).map { _ in
            let start = p(coordinate(), coordinate())
            return (start, p(coordinate(), coordinate()))
        }
    }

    func testRowsEqualTheUnionOfDisksAlongTheLine() {
        for radius in [1, 2, 7, 32, 128] {
            for (start, end) in randomStrokes(count: 3, seed: UInt64(radius)) + [(p(-5, 9), p(-5, 9))] {
                let rows = BrushShape.strokeRows(from: start, to: end, radius: radius)
                XCTAssertEqual(cells(rows), diskUnion(centers: line(from: start, to: end), radius: radius),
                               "radius \(radius) from \(start) to \(end)")
                XCTAssertEqual(rows.map(\.y), rows.map(\.y).sorted())
                XCTAssertEqual(Set(rows.map(\.y)).count, rows.count)
            }
        }
    }

    func testWithoutTheStartDiskRowsMatchFixtureStroke() {
        for radius in 1...10 {
            for (start, end) in randomStrokes(count: 6, seed: 100 + UInt64(radius)) {
                let rows = BrushShape.strokeRows(from: start, to: end, radius: radius, includeStart: false)
                XCTAssertEqual(cells(rows), Set(FixtureStroke.cells(from: start, to: end, radius: radius)),
                               "radius \(radius) from \(start) to \(end)")
            }
        }
    }

    func testAStationaryStrokeWithoutItsStartIsEmpty() {
        XCTAssertEqual(BrushShape.strokeRows(from: p(3, 4), to: p(3, 4), radius: 32, includeStart: false), [])
    }

    func testRowsAreClippedToTheCoordinateBounds() {
        let upper = Simulation.coordinateBounds.upperBound
        let lower = Simulation.coordinateBounds.lowerBound
        for (start, end) in [(p(upper - 3, upper), p(upper, upper - 20)), (p(lower, lower + 2), p(lower + 9, lower))] {
            let rows = BrushShape.strokeRows(from: start, to: end, radius: 32)
            XCTAssertEqual(cells(rows), diskUnion(centers: line(from: start, to: end), radius: 32))
        }
    }

    func testHalfWidthIsTheLastOffsetInsideTheDisk() throws {
        for radius in 1...BrushShape.maxRadius {
            for dy in 0..<radius {
                let width = try XCTUnwrap(BrushShape.halfWidth(radius: radius, dy: dy))
                XCTAssertLessThan(width * width + dy * dy, radius * radius)
                XCTAssertGreaterThanOrEqual((width + 1) * (width + 1) + dy * dy, radius * radius)
                XCTAssertEqual(BrushShape.halfWidth(radius: radius, dy: -dy), width)
            }
            XCTAssertNil(BrushShape.halfWidth(radius: radius, dy: radius))
            XCTAssertNil(BrushShape.halfWidth(radius: radius, dy: -radius))
        }
    }
}

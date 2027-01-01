@testable import SimulationCore
import WorldTestSupport
import XCTest

/// `AcidContainment` on small grids: acid that could eat its way into a
/// protected cell becomes rock, all other acid stays.
final class AcidContainmentTests: XCTestCase {
    private let width = 16
    private let height = 16
    /// Column-gated rock dissolves next to acid in this column, not in the next.
    private let openColumn = 8

    private func rock() -> [[Material]] {
        [[Material]](repeating: [Material](repeating: .solid, count: width), count: height)
    }

    private func key(_ gx: Int, _ gy: Int) -> Int { gy * width + gx }

    /// The grid after 300 ticks as a world of its own.
    private func simulated(_ grid: [[Material]], seed: UInt64 = 1) throws -> [[Material]] {
        let (columns, rows) = (grid[0].count, grid.count)
        func position(_ gx: Int, _ gy: Int) -> CellPosition { CellPosition(x: gx - columns / 2, y: gy - rows / 2) }
        var simulation = Simulation(seed: seed)
        for gy in 0..<rows {
            for gx in 0..<columns where grid[gy][gx] != .empty {
                try simulation.enqueue(SimulationCommand(tick: 1, position: position(gx, gy), material: grid[gy][gx]))
            }
        }
        for _ in 0..<300 { try simulation.advance() }
        return (0..<rows).map { gy in (0..<columns).map { simulation.material(at: position($0, gy)) } }
    }

    private func contained(_ grid: [[Material]], protected: Set<Int>) -> [[Material]] {
        var result = grid
        AcidContainment(width: width, height: height).contain(grid: &result, protected: protected)
        return result
    }

    /// Each acid cell dissolves one cell: two cells of acid open a tunnel of
    /// two and no more.
    func testAcidReachesAsManyCellsAsItHas() {
        var grid = rock()
        grid[10][openColumn] = .acid
        grid[11][openColumn] = .acid
        var expected = grid
        XCTAssertEqual(contained(grid, protected: [key(openColumn, 7)]), expected, "three cells down is out of reach")
        expected[10][openColumn] = .solid
        expected[11][openColumn] = .solid
        XCTAssertEqual(contained(grid, protected: [key(openColumn, 8)]), expected, "two cells down is in reach")
    }

    func testReachHoldsTheAcidAndWhatItCanDissolve() {
        for (column, expected) in [
            (openColumn, [key(openColumn, 9), key(openColumn - 1, 10), key(openColumn, 10),
                          key(openColumn + 1, 10), key(openColumn, 11)]),
            (openColumn + 1, [key(openColumn + 1, 10)])
        ] {
            var grid = rock()
            grid[10][column] = .acid
            let reach = AcidContainment(width: width, height: height).reach(in: grid)
            XCTAssertEqual(reach.indices.filter { reach[$0] }, expected, "acid in column \(column)")
        }
    }

    func testColumnGatedRockStopsAcidOutsideItsColumns() {
        var grid = rock()
        grid[10][openColumn + 1] = .acid
        XCTAssertEqual(contained(grid, protected: [key(openColumn + 1, 9)]), grid)
    }

    /// Acid dissolves the cell above it but does not climb into the hole.
    func testAcidDoesNotClimb() {
        var grid = rock()
        for gx in openColumn...(openColumn + 2) { grid[5][gx] = .acid }
        XCTAssertEqual(contained(grid, protected: [key(openColumn, 7)]), grid, "two cells up is out of reach")
        XCTAssertEqual(contained(grid, protected: [key(openColumn, 6)])[5][openColumn], .solid,
                       "the cell above is in reach")
    }

    /// Two bodies that can meet on the way dissolve the tunnel together, so
    /// both go although neither reaches the cell alone.
    func testBodiesThatMeetCountTogether() {
        var lone = rock()
        lone[10][openColumn] = .acid
        let protected: Set<Int> = [key(openColumn, 7)]
        XCTAssertEqual(contained(lone, protected: protected), lone, "one cell of acid does not reach three down")

        var pair = lone
        pair[12][openColumn] = .acid
        pair[14][openColumn] = .acid
        let result = contained(pair, protected: protected)
        for gy in [10, 12, 14] {
            XCTAssertEqual(result[gy][openColumn], .solid, "row \(gy)")
        }
    }

    /// Gated rock that one body opens from below lets another in sideways, although
    /// neither reaches the cell behind it alone: both go.
    func testBodyEntersRockAnotherOpens() throws {
        var grid = rock()
        grid[9][openColumn] = .acid
        for (gx, gy) in [(openColumn, 8), (openColumn - 2, 9), (openColumn - 1, 9), (openColumn + 1, 9)] {
            grid[gy][gx] = .crystal
        }
        let behind = (openColumn + 1, 10)
        XCTAssertEqual(contained(grid, protected: [key(behind.0, behind.1)]), grid, "one body alone")
        for gx in (openColumn - 2)...(openColumn - 1) { grid[10][gx] = .acid }
        XCTAssertEqual(try simulated(grid)[behind.1][behind.0], .empty, "the acid does not get behind the rock")

        let result = contained(grid, protected: [key(behind.0, behind.1)])
        XCTAssertFalse(result.joined().contains(.acid))
        XCTAssertEqual(try simulated(result)[behind.1][behind.0], .solid)
    }

    func testAcidProofCellsStopAcid() throws {
        let acidProof = try XCTUnwrap(Material.allCases.first {
            $0.properties.phase == .static
                && $0.properties.corrodibility == MaterialProperties.Corrodibility.acidProof
        })
        var grid = rock()
        for gy in 9...12 { grid[gy][openColumn] = .acid }
        for gx in 0..<width { grid[8][gx] = acidProof }
        XCTAssertEqual(contained(grid, protected: [key(openColumn, 7)]), grid, "\(acidProof) did not stop the acid")
    }

    /// Random rock, caves, veins and two pools, from the day's seed: once contained,
    /// no protected cell is ever dissolved.
    func testContainedAcidNeverDissolvesAProtectedCell() throws {
        let (width, height) = (48, 32)
        var dissolvedBefore = 0, acidLeft = 0
        for index in UInt64(0)..<40 {
            let seed = DailyWorld.seed &+ index
            var random = SplitMix64(seed: seed)
            func next(_ range: ClosedRange<Int>) -> Int {
                range.lowerBound + Int(random.next() % UInt64(range.count))
            }
            var grid = [[Material]](repeating: [Material](repeating: .solid, count: width), count: height)
            func fill(columns: ClosedRange<Int>, rows: ClosedRange<Int>, with material: Material) {
                for gy in rows {
                    for gx in columns { grid[gy][gx] = material }
                }
            }
            for material in [Material.sandstone, .crystal, .sand, .empty, .empty, .empty, .empty] {
                let (left, bottom) = (next(1...34), next(1...22))
                fill(columns: left...(left + next(2...12)), rows: bottom...(bottom + next(1...8)), with: material)
            }
            for _ in 0..<2 {
                let (left, row) = (next(2...42), next(8...29))
                fill(columns: left...(left + next(1...3)), rows: row...row, with: .acid)
            }
            var protected = Set<Int>()
            while protected.count < 40 {
                let (gx, gy) = (next(1...(width - 2)), next(1...(height - 2)))
                if grid[gy][gx].properties.phase == .static { protected.insert(gy * width + gx) }
            }
            func dissolved(_ start: [[Material]]) throws -> [Int] {
                let end = try simulated(start, seed: seed)
                return protected.filter { end[$0 / width][$0 % width] != start[$0 / width][$0 % width] }.sorted()
            }
            var contained = grid
            AcidContainment(width: width, height: height).contain(grid: &contained, protected: protected)
            dissolvedBefore += try dissolved(grid).count
            acidLeft += contained.joined().filter { $0 == .acid }.count
            XCTAssertEqual(try dissolved(contained), [], "seed \(seed)")
        }
        XCTAssertGreaterThan(dissolvedBefore, 0, "no acid ate a protected cell to begin with")
        XCTAssertGreaterThan(acidLeft, 0, "containment left no acid")
    }

    func testNoProtectedCellsChangeNothing() {
        var grid = rock()
        grid[10][openColumn] = .acid
        XCTAssertEqual(contained(grid, protected: []), grid)
    }
}

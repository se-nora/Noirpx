@testable import SimulationCore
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

    func testNoProtectedCellsChangeNothing() {
        var grid = rock()
        grid[10][openColumn] = .acid
        XCTAssertEqual(contained(grid, protected: []), grid)
    }
}

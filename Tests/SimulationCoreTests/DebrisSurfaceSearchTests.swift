import XCTest
@testable import SimulationCore

/// The breadth-first search of waiting debris on its own, over cell sets
/// instead of a world.
final class DebrisSurfaceSearchTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { CellPosition(x: x, y: y) }

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> Set<CellPosition> {
        Set(y.flatMap { y in x.map { p($0, y) } })
    }

    /// Searches from `start`; every restable cell is also passable.
    private func search(_ search: inout DebrisSurfaceSearch, from start: CellPosition,
                        passable: Set<CellPosition>,
                        restable: Set<CellPosition>) -> DebrisSurfaceSearch.Result {
        search.nearestRestingCell(from: start,
                                  passable: { passable.contains($0) || restable.contains($0) },
                                  restable: { restable.contains($0) })
    }

    func testRestableStartIsTheResult() {
        var searches = DebrisSurfaceSearch()
        let result = search(&searches, from: p(0, 0), passable: [], restable: [p(0, 0), p(0, 1)])
        XCTAssertEqual(result, .init(cell: p(0, 0), visitedCount: 1))
    }

    func testEquallyNearCellsAreTriedUpLeftRightDown() {
        let order = [p(0, 1), p(-1, 0), p(1, 0), p(0, -1)]
        for first in order.indices {
            var searches = DebrisSurfaceSearch()
            let result = search(&searches, from: p(0, 0), passable: [], restable: Set(order[first...]))
            XCTAssertEqual(result.cell, order[first])
        }
    }

    func testNearestCellWinsAcrossNegativeOrigin() {
        var searches = DebrisSurfaceSearch()
        // Five steps to the lower left, seven to the upper right.
        let result = search(&searches, from: p(1, 1), passable: cells(x: -4...5, y: -4...5),
                            restable: [p(-2, -1), p(5, 4)])
        XCTAssertEqual(result.cell, p(-2, -1))
    }

    func testStartMayBeImpassable() {
        var searches = DebrisSurfaceSearch()
        let result = search(&searches, from: p(0, 0), passable: [p(1, 0)], restable: [p(2, 0)])
        XCTAssertEqual(result.cell, p(2, 0))
    }

    func testSearchNeverUsesDiagonalGap() {
        let diagonals = [p(1, 1), p(-1, 1), p(1, -1), p(-1, -1)]
        var searches = DebrisSurfaceSearch()
        let sealed = search(&searches, from: p(0, 0), passable: [], restable: Set(diagonals))
        XCTAssertEqual(sealed, .init(cell: nil, visitedCount: 1))

        // The same gap one step into the walk.
        searches = DebrisSurfaceSearch()
        let sealedPocket = search(&searches, from: p(0, 0), passable: [p(1, 0)], restable: [p(2, 1)])
        XCTAssertEqual(sealedPocket, .init(cell: nil, visitedCount: 2))
    }

    func testSealedParticlesShareOneSearch() {
        // 64 x 64 cells across four chunks.
        let region = cells(x: -32...31, y: -32...31)
        var searches = DebrisSurfaceSearch()
        var visitedCount = 0
        for number in 0..<512 {
            let start = p(number * 7 % 64 - 32, number * 13 / 64 % 64 - 32)
            let result = search(&searches, from: start, passable: region, restable: [])
            XCTAssertNil(result.cell)
            visitedCount += result.visitedCount
        }
        XCTAssertEqual(visitedCount, region.count)
    }

    func testSealedCellsDoNotHideAnotherRegion() {
        var searches = DebrisSurfaceSearch()
        let passable = cells(x: 0...3, y: 0...3).union(cells(x: 10...13, y: 0...3))
        XCTAssertNil(search(&searches, from: p(0, 0), passable: passable, restable: [p(12, 4)]).cell)
        XCTAssertEqual(search(&searches, from: p(10, 0), passable: passable, restable: [p(12, 4)]).cell, p(12, 4))
        XCTAssertEqual(search(&searches, from: p(11, 1), passable: passable, restable: [p(12, 4)]).cell, p(12, 4),
                       "a successful search seals nothing")
    }

    func testOnlySuccessfulSearchesUseTheBudget() {
        // A sealed region and an open corridor, each longer than the budget.
        let sealed = cells(x: 0...99, y: 0...99)
        let corridor = cells(x: 0...(debrisSearchCellsPerTick + 9), y: 200...200)
        let opening = p(debrisSearchCellsPerTick + 10, 200)
        let near = p(0, 300)
        var searches = DebrisWaitingSearches()
        func nearest(from start: CellPosition) -> CellPosition? {
            searches.nearestRestingCell(from: start, blocksCharacter: true,
                                        passable: { sealed.contains($0) || corridor.contains($0) || $0 == opening },
                                        restable: { $0 == opening || $0 == near })
        }
        XCTAssertGreaterThan(sealed.count, debrisSearchCellsPerTick)
        XCTAssertNil(nearest(from: p(0, 0)))
        XCTAssertEqual(nearest(from: near), near, "the sealed search used no budget")
        XCTAssertEqual(nearest(from: p(0, 200)), opening, "a started search always finishes")
        XCTAssertNil(nearest(from: near), "the budget is used up")
    }

    func testMaterialClassesAreSealedApart() {
        // Only blocking materials are barred from the one empty cell.
        let opening = p(1, 0)
        var searches = DebrisWaitingSearches()
        for blocksCharacter in [true, false] {
            let cell = searches.nearestRestingCell(from: p(0, 0), blocksCharacter: blocksCharacter,
                                                   passable: { $0 == opening },
                                                   restable: { $0 == opening && !blocksCharacter })
            XCTAssertEqual(cell, blocksCharacter ? nil : opening)
        }
    }
}

import XCTest
@testable import SimulationCore

/// The search of waiting debris on its own, over cell sets instead of a world.
final class DebrisSurfaceSearchTests: XCTestCase {
    private typealias ChunkMap = [ChunkPosition: DebrisChunkRows]

    private func p(_ x: Int, _ y: Int) -> CellPosition { CellPosition(x: x, y: y) }

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> Set<CellPosition> {
        Set(y.flatMap { y in x.map { p($0, y) } })
    }

    /// The chunks of a world whose other cells are all solid.
    private func chunkMap(filled: Set<CellPosition>, empty: Set<CellPosition>,
                          body: Set<CellPosition> = []) -> ChunkMap {
        var map = ChunkMap()
        func mark(_ cells: Set<CellPosition>, _ rows: WritableKeyPath<DebrisChunkRows, [UInt64]>) {
            for cell in cells {
                let (chunk, index) = SimulationGrid.locate(cell)
                map[chunk, default: .closed][keyPath: rows][index / 64] |= 1 << UInt64(index % 64)
            }
        }
        mark(filled.subtracting(empty), \.filled)
        mark(empty, \.empty)
        mark(body, \.body)
        return map
    }

    private func search(_ search: inout DebrisSurfaceSearch, from start: CellPosition, in map: ChunkMap,
                        blocksCharacter: Bool = true) -> DebrisSurfaceSearch.Result {
        search.nearestRestingCell(from: start, blocksCharacter: blocksCharacter, rows: { map[$0] ?? .closed })
    }

    func testRestableStartIsTheResult() {
        var searches = DebrisSurfaceSearch()
        let map = chunkMap(filled: [], empty: [p(0, 0), p(0, 1)])
        XCTAssertEqual(search(&searches, from: p(0, 0), in: map), .init(cell: p(0, 0), visitedCount: 1))
    }

    func testEquallyNearCellsAreTriedUpLeftRightDown() {
        let order = [p(0, 1), p(-1, 0), p(1, 0), p(0, -1)]
        for first in order.indices {
            var searches = DebrisSurfaceSearch()
            let map = chunkMap(filled: [], empty: Set(order[first...]))
            XCTAssertEqual(search(&searches, from: p(0, 0), in: map).cell, order[first])
        }
    }

    func testNearestCellWinsAcrossNegativeOrigin() {
        var searches = DebrisSurfaceSearch()
        // Five steps to the lower left, seven to the upper right.
        let map = chunkMap(filled: cells(x: -4...5, y: -4...5), empty: [p(-2, -1), p(5, 4)])
        XCTAssertEqual(search(&searches, from: p(1, 1), in: map).cell, p(-2, -1))
    }

    func testNearestOutletMayLieInConnectedPool() {
        let pools = cells(x: 0...2, y: 0...9).union(cells(x: 4...6, y: 0...3))
        let surfaces = cells(x: 0...2, y: 10...10).union(cells(x: 4...6, y: 4...4))
        var searches = DebrisSurfaceSearch()
        let joined = chunkMap(filled: pools.union([p(3, 0)]), empty: surfaces)
        XCTAssertEqual(search(&searches, from: p(2, 5), in: joined).cell, p(4, 4))

        searches = DebrisSurfaceSearch()
        let apart = chunkMap(filled: pools, empty: surfaces)
        XCTAssertEqual(search(&searches, from: p(2, 5), in: apart).cell, p(2, 10))
    }

    func testStartMayBeImpassable() {
        var searches = DebrisSurfaceSearch()
        let map = chunkMap(filled: [p(1, 0)], empty: [p(2, 0)])
        XCTAssertEqual(search(&searches, from: p(0, 0), in: map).cell, p(2, 0))
    }

    func testSearchNeverUsesDiagonalGap() {
        var searches = DebrisSurfaceSearch()
        let diagonals = chunkMap(filled: [], empty: [p(1, 1), p(-1, 1), p(1, -1), p(-1, -1)])
        XCTAssertEqual(search(&searches, from: p(0, 0), in: diagonals), .init(cell: nil, visitedCount: 1))

        // The same gap one step into the walk.
        searches = DebrisSurfaceSearch()
        let pocket = chunkMap(filled: [p(1, 0)], empty: [p(2, 1)])
        XCTAssertEqual(search(&searches, from: p(0, 0), in: pocket), .init(cell: nil, visitedCount: 1))
    }

    func testSealedParticlesShareOneSearch() {
        // 64 x 64 cells across four chunks: two pieces per row.
        let map = chunkMap(filled: cells(x: -32...31, y: -32...31), empty: [])
        var searches = DebrisSurfaceSearch()
        var visitedCount = 0
        for number in 0..<512 {
            let start = p(number * 7 % 64 - 32, number * 13 / 64 % 64 - 32)
            let result = search(&searches, from: start, in: map)
            XCTAssertNil(result.cell)
            visitedCount += result.visitedCount
        }
        XCTAssertEqual(visitedCount, 128)
    }

    func testFloodedActiveRegionCostsOnePiecePerRow() {
        let flooded = DebrisChunkRows(empty: DebrisChunkRows.noCells,
                                      filled: [UInt64](repeating: .max, count: 64), body: DebrisChunkRows.noCells)
        var searches = DebrisSurfaceSearch()
        var loads: [ChunkPosition: Int] = [:]
        var visitedCount = 0
        for number in 0..<512 {
            let result = searches.nearestRestingCell(
                from: p(number * 37 % 576, number * 101 % 576), blocksCharacter: number % 2 == 0,
                rows: { chunk in
                    loads[chunk, default: 0] += 1
                    return (0...8).contains(chunk.x) && (0...8).contains(chunk.y) ? flooded : .closed
                })
            XCTAssertNil(result.cell)
            visitedCount += result.visitedCount
        }
        XCTAssertEqual(visitedCount, 9 * 576)
        XCTAssertEqual(loads.values.max(), 1, "each chunk is read once")
    }

    func testSealedCellsDoNotHideAnotherRegion() {
        var searches = DebrisSurfaceSearch()
        let map = chunkMap(filled: cells(x: 0...3, y: 0...3).union(cells(x: 10...13, y: 0...3)), empty: [p(12, 4)])
        XCTAssertNil(search(&searches, from: p(0, 0), in: map).cell)
        XCTAssertEqual(search(&searches, from: p(10, 0), in: map).cell, p(12, 4))
        XCTAssertEqual(search(&searches, from: p(11, 1), in: map).cell, p(12, 4), "a successful search seals nothing")
    }

    func testOnlySuccessfulSearchesUseTheBudget() {
        // A sealed and an open column, each longer than the budget.
        let height = debrisSearchRowsPerTick + 10
        let near = p(20, 0)
        let map = chunkMap(filled: cells(x: 0...0, y: 0...height - 1).union(cells(x: 10...10, y: 0...height - 1)),
                           empty: [p(10, height), near])
        var searches = DebrisSurfaceSearch()
        XCTAssertEqual(search(&searches, from: p(0, 0), in: map), .init(cell: nil, visitedCount: height))
        XCTAssertEqual(search(&searches, from: near, in: map).cell, near, "the sealed search used no budget")
        XCTAssertEqual(search(&searches, from: p(10, 0), in: map), .init(cell: p(10, height), visitedCount: height),
                       "a started search always finishes")
        XCTAssertEqual(search(&searches, from: near, in: map), .init(cell: nil, visitedCount: 0),
                       "the budget is used up")
    }

    func testSealIsSharedBetweenMaterialClasses() {
        let pocket = cells(x: 0...3, y: 0...0)
        for blocksCharacter in [true, false] {
            var searches = DebrisSurfaceSearch()
            let map = chunkMap(filled: pocket, empty: [])
            XCTAssertEqual(search(&searches, from: p(0, 0), in: map, blocksCharacter: blocksCharacter),
                           .init(cell: nil, visitedCount: 1))
            XCTAssertEqual(search(&searches, from: p(2, 0), in: map, blocksCharacter: !blocksCharacter),
                           .init(cell: nil, visitedCount: 0))
        }

        // Only blocking materials are barred from an empty cell in the player's body.
        var searches = DebrisSurfaceSearch()
        let map = chunkMap(filled: pocket, empty: [p(4, 0)], body: [p(4, 0)])
        XCTAssertNil(search(&searches, from: p(0, 0), in: map, blocksCharacter: true).cell)
        XCTAssertEqual(search(&searches, from: p(0, 0), in: map, blocksCharacter: false).cell, p(4, 0))
    }

    func testSolidStartIsSealedForItsOwnClassOnly() {
        // The solid start joins two regions, and only one of them has a body cell.
        let map = chunkMap(filled: [p(-1, 0), p(1, 0)], empty: [p(-2, 0)], body: [p(-2, 0)])
        var searches = DebrisSurfaceSearch()
        XCTAssertNil(search(&searches, from: p(-1, 0), in: map, blocksCharacter: true).cell)
        XCTAssertNil(search(&searches, from: p(0, 0), in: map, blocksCharacter: true).cell)
        XCTAssertEqual(search(&searches, from: p(0, 0), in: map, blocksCharacter: false).cell, p(-2, 0))
    }

    func testDepositsChangeLaterSearches() {
        // Two empty cells on a column of three filled ones.
        let map = chunkMap(filled: cells(x: 0...0, y: 0...2), empty: cells(x: 0...0, y: 3...4))
        for (material, second) in [(Material.sand, p(0, 4)), (.solid, nil)] {
            var searches = DebrisSurfaceSearch()
            XCTAssertEqual(search(&searches, from: p(0, 0), in: map).cell, p(0, 3))
            searches.recordDeposit(of: material, at: p(0, 3))
            XCTAssertEqual(search(&searches, from: p(0, 0), in: map).cell, second, "\(material)")
        }
    }

    func testRowClassMatchesEveryMaterialPhase() {
        for material in Material.allCases {
            let expected: UInt8
            if material == .empty {
                expected = DebrisChunkRows.emptyClass
            } else if material.properties.phase == .static {
                expected = 0
                XCTAssertTrue(material.blocksCharacter, "\(material)")
            } else {
                expected = DebrisChunkRows.filledClass
            }
            XCTAssertEqual(DebrisChunkRows.classByRawValue[Int(material.rawValue)], expected, "\(material)")
        }
    }

    // MARK: - Against a cell by cell flood

    /// A small world in flat arrays; every cell outside it is solid.
    private struct CellWorld {
        enum Content { case solid, filled, empty }

        static let xs = -70...69
        static let ys = -5...4
        var contents: [Content] = []
        var isBody: [Bool] = []

        init(random: inout SplitMix64) {
            let solidPercent = 2 + random.next() % 39
            let emptyPercent = random.next() % 11
            for _ in 0..<Self.xs.count * Self.ys.count {
                let roll = random.next() % 100
                contents.append(roll < solidPercent ? .solid : (roll < solidPercent + emptyPercent ? .empty : .filled))
                isBody.append(contents.last == .empty && random.next() % 2 == 0)
            }
        }

        func index(_ cell: CellPosition) -> Int? {
            guard Self.xs.contains(cell.x) && Self.ys.contains(cell.y) else { return nil }
            return (cell.y - Self.ys.lowerBound) * Self.xs.count + cell.x - Self.xs.lowerBound
        }

        func cell(_ index: Int) -> CellPosition {
            CellPosition(x: index % Self.xs.count + Self.xs.lowerBound, y: index / Self.xs.count + Self.ys.lowerBound)
        }

        func rows(of chunk: ChunkPosition) -> DebrisChunkRows {
            var rows = DebrisChunkRows.closed
            for index in contents.indices {
                let (owner, local) = SimulationGrid.locate(cell(index))
                guard owner == chunk else { continue }
                let bit = UInt64(1) << UInt64(local % 64)
                if contents[index] == .empty { rows.empty[local / 64] |= bit }
                if contents[index] == .filled { rows.filled[local / 64] |= bit }
                if isBody[index] { rows.body[local / 64] |= bit }
            }
            return rows
        }

        /// The nearest resting cell, and whether the region holds an empty body cell.
        func flood(from start: Int, blocksCharacter: Bool) -> (nearest: Int?, holdsEmptyBodyCell: Bool) {
            func isRestable(_ index: Int) -> Bool {
                contents[index] == .empty && !(blocksCharacter && isBody[index])
            }
            func order(_ index: Int) -> (Int, Int, Int) {
                let from = cell(start), to = cell(index)
                return (abs(to.x - from.x) + abs(to.y - from.y), -to.y, to.x)
            }
            if isRestable(start) { return (start, false) }
            var queue = [start]
            var seen: Set<Int> = [start]
            var head = 0
            var outlets: [Int] = []
            while head < queue.count {
                let from = cell(queue[head])
                head += 1
                for next in [CellPosition(x: from.x, y: from.y + 1), CellPosition(x: from.x - 1, y: from.y),
                             CellPosition(x: from.x + 1, y: from.y), CellPosition(x: from.x, y: from.y - 1)] {
                    guard let next = index(next), contents[next] != .solid, seen.insert(next).inserted else { continue }
                    if isRestable(next) { outlets.append(next) } else { queue.append(next) }
                }
            }
            return (outlets.min { order($0) < order($1) }, queue.contains { contents[$0] == .empty })
        }
    }

    func testMatchesCellByCellReference() {
        var random = SplitMix64(seed: 20_261)
        var solidStartsFound = 0
        var solidStartsSealed = 0
        var bodyCellsFoundAfterSeal = 0
        for number in 0..<200 {
            var world = CellWorld(random: &random)
            var searches = DebrisSurfaceSearch()
            var successfulPieces = 0
            var isSealedAroundBodyCell = false
            for step in 0..<16 {
                let wantsSolid = random.next() % 4 == 0
                let candidates = world.contents.indices.filter { (world.contents[$0] == .solid) == wantsSolid }
                let start = candidates[Int(random.next() % UInt64(candidates.count))]
                let blocksCharacter = random.next() % 2 == 0
                let expected = world.flood(from: start, blocksCharacter: blocksCharacter)
                let result = searches.nearestRestingCell(from: world.cell(start), blocksCharacter: blocksCharacter,
                                                         rows: { world.rows(of: $0) })
                XCTAssertEqual(result.cell, expected.nearest.map(world.cell), "world \(number), step \(step)")

                guard let nearest = expected.nearest else {
                    if wantsSolid { solidStartsSealed += 1 }
                    if blocksCharacter && expected.holdsEmptyBodyCell { isSealedAroundBodyCell = true }
                    continue
                }
                if wantsSolid { solidStartsFound += 1 }
                if !blocksCharacter && world.isBody[nearest] && isSealedAroundBodyCell { bodyCellsFoundAfterSeal += 1 }
                successfulPieces += result.visitedCount
                XCTAssertLessThan(successfulPieces, debrisSearchRowsPerTick)
                let material: Material = blocksCharacter ? (random.next() % 2 == 0 ? .solid : .sand) : .water
                world.contents[nearest] = material == .solid ? .solid : .filled
                searches.recordDeposit(of: material, at: world.cell(nearest))
            }
        }
        XCTAssertGreaterThanOrEqual(solidStartsFound, 20)
        XCTAssertGreaterThanOrEqual(solidStartsSealed, 20)
        XCTAssertGreaterThanOrEqual(bodyCellsFoundAfterSeal, 20)
    }
}

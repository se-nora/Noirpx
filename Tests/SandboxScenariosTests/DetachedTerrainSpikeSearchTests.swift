@testable import SimulationCore
import XCTest

/// The detached terrain spike's removed-cell collection and its search, on
/// hand-stamped grids.
final class DetachedTerrainSpikeSearchTests: XCTestCase {
    /// Chunks x -2...1, y -1...1: cells x -128...127, y -64...127.
    private let worldRect = ChunkRegion(x: -2...1, y: -1...1)
    private let ampleLimits = SpikeSearchLimits(maximumPieceCells: 100, maximumVisitedCellsPerTick: 1_000)

    private func cell(_ x: Int, _ y: Int) -> CellPosition { CellPosition(x: x, y: y) }

    private func bar(x: ClosedRange<Int>, y: Int) -> [CellPosition] { x.map { cell($0, y) } }

    private func world(_ cells: [CellPosition]) -> Simulation {
        var simulation = Simulation(seed: 7, worldRect: worldRect)
        for position in cells { simulation.set(.solid, at: position) }
        return simulation
    }

    private func search(_ simulation: Simulation, seeds: [CellPosition], leftovers: [CellPosition] = [],
                        active: ChunkRegion? = nil, limits: SpikeSearchLimits? = nil) -> SpikeSearchResult {
        let area = SpikeSearchArea(worldRect: worldRect, active: active,
                                   resident: simulation.isResidencyGated ? simulation.residentChunks : nil)
        return SpikeSearch.run(seeds: seeds, leftovers: leftovers, snapshot: simulation.snapshot,
                               area: area, limits: limits ?? ampleLimits)
    }

    private func positions(_ result: SpikeSearchResult) -> [[CellPosition]] {
        result.detached.map { $0.cells.map(\.position) }
    }

    private func assertAttached(_ result: SpikeSearchResult, capped: Int = 0, _ message: String = "",
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(result.detached, [], message, file: file, line: line)
        XCTAssertEqual(result.attachedSearches, 1, message, file: file, line: line)
        XCTAssertEqual(result.cappedSearches, capped, message, file: file, line: line)
        XCTAssertEqual(result.leftoverSeeds, [], message, file: file, line: line)
    }

    /// Removes `removed` with `.empty` commands in one tick and returns the
    /// snapshots before and after it.
    private func dig(_ removed: [CellPosition], in simulation: inout Simulation,
                     active: ChunkRegion? = nil) throws -> (before: SimulationSnapshot, after: SimulationSnapshot) {
        let before = simulation.snapshot
        for position in removed {
            try simulation.enqueue(SimulationCommand(tick: before.tick + 1, position: position, material: .empty))
        }
        try simulation.advance(activeChunks: active)
        return (before, simulation.snapshot)
    }

    // MARK: - Pieces

    func testPieceAcrossAChunkBorderIsOnePiece() {
        let cells = bar(x: 54...73, y: 5)
        let result = search(world(cells), seeds: [cell(73, 5)])
        XCTAssertEqual(positions(result), [cells])
        XCTAssertEqual(result.visitedCells, 20)
        XCTAssertEqual(result.attachedSearches, 0)
    }

    func testPieceAcrossNegativeChunkBordersKeepsExactCells() {
        // Cells in all four chunks around the corner at x -1/0, y -1/0.
        let cells = [cell(0, -3), cell(0, -2)] + bar(x: -3...2, y: -1) + [cell(-1, 0), cell(0, 0), cell(-1, 1)]
        let result = search(world(cells), seeds: [cell(-1, 1)])
        XCTAssertEqual(positions(result), [cells])
    }

    func testPieceKeepsMaterialsAndThermalState() {
        let burning = ThermalCellState(temperature: 1_600, isBurning: true, burnElapsed: 3)
        var simulation = world([cell(10, 10)])
        simulation.set(.wood, at: cell(11, 10), thermal: burning)
        let result = search(simulation, seeds: [cell(10, 10)])
        XCTAssertEqual(result.detached, [SpikeDetachedPiece(cells: [
            SpikePieceCell(position: cell(10, 10), material: .solid, thermal: .zero),
            SpikePieceCell(position: cell(11, 10), material: .wood, thermal: burning)
        ])])
    }

    func testSeedOrderDoesNotChangeTheDetachedPieces() {
        let loose = [bar(x: 0...9, y: 0), bar(x: 0...4, y: 10), bar(x: -70 ... -60, y: 20)]
        let anchored = bar(x: 40...45, y: 30)
        var simulation = world(loose.flatMap { $0 } + anchored)
        simulation.set(.sanctuaryWall, at: cell(46, 30))
        // Two seeds per piece, one at each end.
        let seeds = (loose + [anchored]).flatMap { [$0[0], $0[$0.count - 1]] }
        let forward = search(simulation, seeds: seeds)
        let reversed = search(simulation, seeds: seeds.reversed())
        XCTAssertEqual(positions(forward), loose)
        XCTAssertEqual(reversed.detached.count, loose.count)
        XCTAssertEqual(Set(forward.detached), Set(reversed.detached))
    }

    // MARK: - Anchors

    func testPieceTouchingANonResidentChunkIsAttachedUntilTheChunkIsResidentAndActive() throws {
        let nearOnly = ChunkRegion(x: 0...0, y: 0...0)
        let both = ChunkRegion(x: 0...1, y: 0...0)
        func content(_ position: ChunkPosition, _ material: (Int, Int) -> Material) -> ChunkSnapshot {
            ChunkSnapshot(position: position,
                          cells: (0..<SimulationGrid.cellCount).map { material($0 % 64, $0 / 64) })
        }
        var simulation = try Simulation(seed: 7, streamingWorldRect: worldRect, workers: 1)
        try simulation.installResidentChunk(
            content(ChunkPosition(x: 0, y: 0)) { x, y in y == 9 && x >= 50 ? .solid : .empty },
            externallyModified: false)

        let (before, after) = try dig([cell(50, 9)], in: &simulation, active: nearOnly)
        let removed = SpikeSearch.removedStaticCells(previous: before, current: after)
        XCTAssertEqual(removed, [cell(50, 9)])
        let seeds = SpikeSearch.seeds(removed: removed, in: after)
        XCTAssertEqual(seeds, [cell(51, 9)])
        assertAttached(search(simulation, seeds: seeds, active: both), "the chunk beside it is not resident")

        try simulation.installResidentChunk(content(ChunkPosition(x: 1, y: 0)) { _, _ in .empty },
                                            externallyModified: false)
        assertAttached(search(simulation, seeds: seeds, active: nearOnly), "resident but not active")
        XCTAssertEqual(positions(search(simulation, seeds: seeds, active: both)), [bar(x: 51...63, y: 9)])
    }

    func testPieceTouchingAnInactiveChunkIsAttached() {
        let simulation = world(bar(x: 60...63, y: 5))
        let seeds = [cell(60, 5)]
        assertAttached(search(simulation, seeds: seeds, active: ChunkRegion(x: 0...0, y: 0...0)))
        assertAttached(search(simulation, seeds: seeds, active: ChunkRegion(x: 1...1, y: 0...0)),
                       "the piece itself lies in an inactive chunk")
        XCTAssertEqual(search(simulation, seeds: seeds).detached.count, 1, "every chunk active")
    }

    func testPieceTouchingTheWorldEdgeIsAttached() {
        for (name, edge, inside) in [("left", cell(-128, 0), cell(-127, 0)), ("right", cell(127, 0), cell(126, 0)),
                                     ("bottom", cell(0, -64), cell(0, -63)), ("top", cell(0, 127), cell(0, 126))] {
            assertAttached(search(world([inside, edge]), seeds: [inside]), name)
            XCTAssertEqual(positions(search(world([inside]), seeds: [inside])), [[inside]], name)
        }
    }

    func testIndestructibleCellAttachesOnlyByItsSides() {
        let cells = bar(x: 10...14, y: 10)
        var beside = world(cells)
        beside.set(.sanctuaryWall, at: cell(15, 10))
        assertAttached(search(beside, seeds: [cell(10, 10)]))
        XCTAssertEqual(search(beside, seeds: [cell(15, 10)]), SpikeSearchResult(), "never comes free itself")
        var diagonal = world(cells)
        diagonal.set(.sanctuaryWall, at: cell(15, 11))
        XCTAssertEqual(positions(search(diagonal, seeds: [cell(10, 10)])), [cells])
    }

    func testRestingOnPowderOrLiquidDoesNotAttach() {
        let cells = bar(x: 10...14, y: 10)
        for support in [Material.sand, .water] {
            var simulation = world(cells)
            for position in bar(x: 10...14, y: 9) { simulation.set(support, at: position) }
            XCTAssertEqual(positions(search(simulation, seeds: [cell(12, 10)])), [cells], "\(support)")
        }
    }

    func testSearchThatMeetsAnAttachedCellIsAttached() {
        var simulation = world(bar(x: 11...15, y: 10))
        simulation.set(.sanctuaryWall, at: cell(10, 10))
        let result = search(simulation, seeds: [cell(11, 10), cell(13, 10)])
        XCTAssertEqual(result.detached, [])
        XCTAssertEqual(result.attachedSearches, 2)
        XCTAssertEqual(result.visitedCells, 1 + 3, "x 11, then 13, 12 and 14 until 12 meets 11")
    }

    // MARK: - Cap, budget and leftovers

    func testPieceAtTheCapDetachesAndOneCellAboveItIsAttached() {
        let limits = SpikeSearchLimits(maximumPieceCells: 12, maximumVisitedCellsPerTick: 100)
        let atCap = bar(x: 58...69, y: 5)
        let detached = search(world(atCap), seeds: [cell(58, 5)], limits: limits)
        XCTAssertEqual(positions(detached), [atCap])
        XCTAssertEqual(detached.cappedSearches, 0)
        let above = search(world(atCap + [cell(70, 5)]), seeds: [cell(58, 5)], limits: limits)
        assertAttached(above, capped: 1)
        XCTAssertEqual(above.visitedCells, 13)
    }

    func testBudgetLeavesSeedsForTheNextTicksInOrder() {
        let limits = SpikeSearchLimits(maximumPieceCells: 10, maximumVisitedCellsPerTick: 11)
        let pieces = [0, 10, 20].map { bar(x: 0...7, y: $0) }
        let seeds = pieces.map { $0[0] }
        var simulation = world(pieces.flatMap { $0 })

        let first = search(simulation, seeds: seeds, limits: limits)
        XCTAssertEqual(positions(first), [pieces[0]])
        XCTAssertEqual(first.leftoverSeeds, [seeds[1], seeds[2]])
        XCTAssertEqual(first.visitedCells, 11)

        // A new seed that sorts below the leftovers still runs after them.
        simulation.set(.solid, at: cell(0, -10))
        let second = search(simulation, seeds: [cell(0, -10)], leftovers: first.leftoverSeeds, limits: limits)
        XCTAssertEqual(positions(second), [pieces[1]])
        XCTAssertEqual(second.leftoverSeeds, [seeds[2], cell(0, -10)])
        XCTAssertEqual(second.visitedCells, 11)

        let third = search(simulation, seeds: [], leftovers: second.leftoverSeeds, limits: limits)
        XCTAssertEqual(positions(third), [pieces[2], [cell(0, -10)]])
        XCTAssertEqual(third.leftoverSeeds, [])
        XCTAssertEqual(third.visitedCells, 9)
    }

    func testLeftoversHoldNoJudgedOrRepeatedSeed() {
        let limits = SpikeSearchLimits(maximumPieceCells: 10, maximumVisitedCellsPerTick: 11)
        let result = search(world(bar(x: 0...7, y: 0) + bar(x: 0...7, y: 10)),
                            seeds: [cell(0, 0), cell(7, 0), cell(0, 10), cell(7, 10)],
                            leftovers: [cell(0, 0), cell(0, 10)], limits: limits)
        XCTAssertEqual(result.detached.count, 1)
        XCTAssertEqual(result.leftoverSeeds, [cell(0, 10), cell(7, 10)])
    }

    func testLeftoverSeedEmptiedBeforeItRunsIsSkipped() {
        var simulation = world([cell(3, 3)])
        simulation.set(.empty, at: cell(3, 3))
        XCTAssertEqual(search(simulation, seeds: [], leftovers: [cell(3, 3)]), SpikeSearchResult())
    }

    // MARK: - Collection

    func testRemovedCellsAreSortedAcrossChunksAndSeedTheirNeighbors() throws {
        var simulation = world(bar(x: -3...3, y: -1) + bar(x: -3...3, y: 0) + bar(x: 60...66, y: 0))
        simulation.set(.sanctuaryWall, at: cell(67, 0))
        let dug = [cell(-1, -1), cell(0, -1), cell(-1, 0), cell(63, 0), cell(66, 0)]
        let (before, after) = try dig(dug.reversed(), in: &simulation)
        let removed = SpikeSearch.removedStaticCells(previous: before, current: after)
        XCTAssertEqual(removed, dug)
        XCTAssertEqual(SpikeSearch.seeds(removed: removed, in: after),
                       [cell(-2, -1), cell(1, -1), cell(-2, 0), cell(0, 0), cell(62, 0), cell(64, 0), cell(65, 0)],
                       "the indestructible neighbor is no seed")
    }

    func testChunkThatLosesItsLastCellReportsIt() throws {
        var simulation = world([cell(63, 5), cell(64, 5)])
        let (before, after) = try dig([cell(63, 5)], in: &simulation)
        XCTAssertFalse(after.chunks.fullKeys.contains(ChunkPosition(x: 0, y: 0)))
        let removed = SpikeSearch.removedStaticCells(previous: before, current: after)
        XCTAssertEqual(removed, [cell(63, 5)])
        XCTAssertEqual(SpikeSearch.seeds(removed: removed, in: after), [cell(64, 5)])
    }

    func testOnlyStaticCellsTurnedNonStaticAreRemoved() {
        var simulation = world(bar(x: 0...2, y: 5))
        simulation.set(.sand, at: cell(5, 5))
        simulation.set(.water, at: cell(6, 5))
        let before = simulation.snapshot
        XCTAssertEqual(SpikeSearch.removedStaticCells(previous: before, current: simulation.snapshot), [])
        simulation.set(.wood, at: cell(0, 5))
        simulation.set(.fire, at: cell(1, 5))
        simulation.set(.empty, at: cell(5, 5))
        simulation.set(.solid, at: cell(6, 5))
        simulation.set(.solid, at: cell(7, 5))
        XCTAssertEqual(SpikeSearch.removedStaticCells(previous: before, current: simulation.snapshot), [cell(1, 5)])
    }

    // MARK: - Materials

    func testSettlingMaterialsAreIceAndPermafrost() {
        XCTAssertEqual(Material.allCases.filter(SpikeSearch.isSettling), [.ice, .permafrost])
        XCTAssertTrue([Material.solid, .wood, .ice, .sanctuaryWall].allSatisfy(SpikeSearch.isStatic))
        XCTAssertFalse([Material.empty, .sand, .water, .steam, .fire].contains(where: SpikeSearch.isStatic))
    }
}

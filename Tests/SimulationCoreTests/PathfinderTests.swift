@testable import SimulationCore
import Darwin
import WorldTestSupport
import XCTest

/// A tile-addressed cell grid. Cells outside it read as rock.
private struct FixtureTerrain {
    static let edge = NavigationGrid.tileEdge

    let origin: CellPosition
    let cellWidth: Int
    let cellHeight: Int
    private var cells: [Material]

    init(tilesWide: Int, tilesHigh: Int, fill: Material = .empty,
         origin: CellPosition = CellPosition(x: 0, y: 0)) {
        self.origin = origin
        cellWidth = tilesWide * Self.edge
        cellHeight = tilesHigh * Self.edge
        cells = [Material](repeating: fill, count: cellWidth * cellHeight)
    }

    func contains(_ cell: CellPosition) -> Bool {
        (origin.x..<origin.x + cellWidth).contains(cell.x)
            && (origin.y..<origin.y + cellHeight).contains(cell.y)
    }

    func materialAt(_ cell: CellPosition) -> Material {
        contains(cell) ? cells[(cell.y - origin.y) * cellWidth + cell.x - origin.x] : .solid
    }

    mutating func set(_ cell: CellPosition, _ material: Material) {
        cells[(cell.y - origin.y) * cellWidth + cell.x - origin.x] = material
    }

    mutating func fillTiles(x: Int, y: Int, w: Int = 1, h: Int = 1, _ material: Material) {
        for cellY in y * Self.edge..<(y + h) * Self.edge {
            for cellX in x * Self.edge..<(x + w) * Self.edge {
                set(CellPosition(x: origin.x + cellX, y: origin.y + cellY), material)
            }
        }
    }

    func center(_ tileX: Int, _ tileY: Int) -> CellPosition {
        CellPosition(x: origin.x + tileX * Self.edge + Self.edge / 2,
                     y: origin.y + tileY * Self.edge + Self.edge / 2)
    }

    /// The tile rule restated from the cells, independent of `NavigationGrid`.
    func terrainClass(ofTileContaining cell: CellPosition) -> PathTerrainClass {
        let x = origin.x + (cell.x - origin.x) / Self.edge * Self.edge
        let y = origin.y + (cell.y - origin.y) / Self.edge * Self.edge
        var classes: [PathTerrainClass] = []
        for cellY in y..<y + Self.edge {
            for cellX in x..<x + Self.edge {
                classes.append(PathTerrainClass(materialAt(CellPosition(x: cellX, y: cellY))))
            }
        }
        let open = classes.filter { $0 != .blocking }
        return open.count < NavigationGrid.minimumOpenCells ? .blocking : open.max() ?? .blocking
    }

    func pathfinder(cap: Int = Int.max) -> Pathfinder {
        Pathfinder(origin: origin, cellWidth: cellWidth, cellHeight: cellHeight,
                   maxSearchNodesPerTick: cap)
    }
}

final class PathfinderTests: XCTestCase {
    private func request(_ id: UInt64, from start: CellPosition, to goal: CellPosition,
                         costLimit: Int = 1 << 30) -> PathRequest {
        PathRequest(requesterId: id, start: start, goal: goal, costLimit: costLimit,
                    movementMode: .ground)
    }

    /// One uncapped tick, so every result is final.
    private func solve(_ terrain: FixtureTerrain, _ requests: [PathRequest]) -> [PathResult] {
        var pathfinder = terrain.pathfinder()
        return pathfinder.step(tick: 1, requests: requests, materialAt: terrain.materialAt)
    }

    private func solve(_ terrain: FixtureTerrain, from start: CellPosition, to goal: CellPosition,
                       costLimit: Int = 1 << 30) -> PathResult {
        solve(terrain, [request(1, from: start, to: goal, costLimit: costLimit)])[0]
    }

    /// Every step moves to one of eight neighbour tiles, onto no wall, and a
    /// diagonal step has two open sides.
    private func assertWalkable(_ path: [CellPosition], in terrain: FixtureTerrain,
                                file: StaticString = #filePath, line: UInt = #line) {
        for cell in path {
            XCTAssertNotEqual(terrain.terrainClass(ofTileContaining: cell), .blocking,
                              "wall tile at \(cell)", file: file, line: line)
        }
        for (from, to) in zip(path, path.dropFirst()) {
            let dx = (to.x - from.x) / FixtureTerrain.edge
            let dy = (to.y - from.y) / FixtureTerrain.edge
            XCTAssertEqual(max(abs(dx), abs(dy)), 1, "\(from) -> \(to)", file: file, line: line)
            if dx != 0 && dy != 0 {
                for side in [CellPosition(x: to.x, y: from.y), CellPosition(x: from.x, y: to.y)] {
                    XCTAssertNotEqual(terrain.terrainClass(ofTileContaining: side), .blocking,
                                      "cut corner \(from) -> \(to)", file: file, line: line)
                }
            }
        }
    }

    /// 16 x 8 tiles split by a wall at column 8 with one gap at row 6.
    private func gapWall(origin: CellPosition = CellPosition(x: 0, y: 0)) -> FixtureTerrain {
        var terrain = FixtureTerrain(tilesWide: 16, tilesHigh: 8, origin: origin)
        terrain.fillTiles(x: 8, y: 0, w: 1, h: 8, .solid)
        terrain.fillTiles(x: 8, y: 6, .empty)
        return terrain
    }

    /// 64 x 32 tiles: three-row corridors joined by gaps at alternating ends.
    private func serpentineMaze() -> FixtureTerrain {
        var maze = FixtureTerrain(tilesWide: 64, tilesHigh: 32)
        for k in 0..<8 {
            let row = 4 * k + 3
            maze.fillTiles(x: 0, y: row, w: 64, h: 1, .solid)
            if row != 31 {
                maze.fillTiles(x: k.isMultiple(of: 2) ? 62 : 0, y: row, w: 2, h: 1, .empty)
            }
        }
        return maze
    }

    /// Fifty requesters in the two top corridors of the maze, one shared goal.
    private func mazeRequests(_ maze: FixtureTerrain, goal: CellPosition? = nil) -> [PathRequest] {
        (0..<50).map { index in
            request(UInt64(index + 1),
                    from: maze.center(2 + 2 * (index % 25), index < 25 ? 29 : 25),
                    to: goal ?? maze.center(1, 1))
        }
    }

    /// Uncapped results by requester, after checking the maze is long enough to
    /// keep a 2000-node cap busy for many ticks.
    private func uncappedMazeResults(_ maze: FixtureTerrain) -> [UInt64: PathResult] {
        let results = solve(maze, mazeRequests(maze))
        XCTAssertTrue(results.allSatisfy { $0.status == .found })
        let total = results.reduce(0) { $0 + $1.expandedNodes }
        XCTAssertGreaterThanOrEqual(total, 48_000)
        return Dictionary(uniqueKeysWithValues: results.map { ($0.requesterId, $0) })
    }

    // MARK: - Routes and costs

    func testPathGoesAroundWallThroughGap() throws {
        let terrain = gapWall()
        let result = solve(terrain, from: terrain.center(2, 1), to: terrain.center(13, 1))

        XCTAssertEqual(result.status, .found)
        let path = try XCTUnwrap(result.path)
        XCTAssertEqual(path.first, terrain.center(2, 1))
        XCTAssertEqual(path.last, terrain.center(13, 1))
        XCTAssertTrue(path.contains(terrain.center(8, 6)))
        assertWalkable(path, in: terrain)
    }

    func testDryRouteBeatsEqualLengthLavaRoute() throws {
        var terrain = FixtureTerrain(tilesWide: 12, tilesHigh: 7, fill: .solid)
        terrain.fillTiles(x: 1, y: 3, .empty)
        terrain.fillTiles(x: 10, y: 3, .empty)
        terrain.fillTiles(x: 2, y: 1, w: 1, h: 5, .empty)
        terrain.fillTiles(x: 9, y: 1, w: 1, h: 5, .empty)
        terrain.fillTiles(x: 2, y: 1, w: 8, h: 1, .empty)
        terrain.fillTiles(x: 2, y: 5, w: 8, h: 1, .empty)
        let start = terrain.center(1, 3)
        let goal = terrain.center(10, 3)
        let dry = solve(terrain, from: start, to: goal)
        XCTAssertEqual(dry.status, .found)

        for (lavaRow, dryRow) in [(1, 5), (5, 1)] {
            var hazard = terrain
            hazard.fillTiles(x: 5, y: lavaRow, .lava)
            let result = solve(hazard, from: start, to: goal)
            let path = try XCTUnwrap(result.path)
            XCTAssertFalse(path.contains(hazard.center(5, lavaRow)))
            XCTAssertTrue(path.contains(hazard.center(5, dryRow)))
            XCTAssertEqual(result.totalCost, dry.totalCost)
        }
    }

    func testSealedGoalReturnsNoPath() {
        var terrain = FixtureTerrain(tilesWide: 16, tilesHigh: 16)
        terrain.fillTiles(x: 5, y: 5, w: 5, h: 5, .solid)
        let result = solve(terrain, from: terrain.center(1, 1), to: terrain.center(7, 7))

        XCTAssertEqual(result.status, .unreachable)
        XCTAssertNil(result.path)
        XCTAssertEqual(result.totalCost, 0)
    }

    func testRouteOverCostLimitReturnsNoPath() {
        let corridor = FixtureTerrain(tilesWide: 8, tilesHigh: 1)
        for k in [3, 6] {
            let short = solve(corridor, from: corridor.center(0, 0), to: corridor.center(k, 0),
                              costLimit: k * 1000 - 1)
            XCTAssertEqual(short.status, .unreachable)
            XCTAssertNil(short.path)
            // The heuristic alone exceeds the limit, so the start is never pushed.
            XCTAssertEqual(short.expandedNodes, 0)

            let exact = solve(corridor, from: corridor.center(0, 0), to: corridor.center(k, 0),
                              costLimit: k * 1000)
            XCTAssertEqual(exact.status, .found)
            XCTAssertEqual(exact.totalCost, k * 1000)
        }

        // A detour: the limit also prunes while the search runs.
        let terrain = gapWall()
        let start = terrain.center(2, 1)
        let goal = terrain.center(13, 1)
        let cost = solve(terrain, from: start, to: goal).totalCost
        let pruned = solve(terrain, from: start, to: goal, costLimit: cost - 1)
        XCTAssertEqual(pruned.status, .unreachable)
        XCTAssertGreaterThan(pruned.expandedNodes, 0)
        XCTAssertEqual(solve(terrain, from: start, to: goal, costLimit: cost).status, .found)
    }

    // MARK: - Tile classification

    /// Class of the single tile after writing `count` cells of each material in
    /// row order into an empty tile.
    private func tileClass(_ runs: [(material: Material, count: Int)]) -> PathTerrainClass {
        var terrain = FixtureTerrain(tilesWide: 1, tilesHigh: 1)
        var next = 0
        for run in runs {
            for _ in 0..<run.count {
                terrain.set(CellPosition(x: next % 8, y: next / 8), run.material)
                next += 1
            }
        }
        var grid = NavigationGrid(origin: terrain.origin, cellWidth: 8, cellHeight: 8)
        return grid.terrain(ofTile: 0, tick: 1, materialAt: terrain.materialAt)
    }

    func testSingleBlockingCellKeepsTileOpenAndFree() {
        let open = FixtureTerrain(tilesWide: 8, tilesHigh: 1)
        var pebble = open
        pebble.set(CellPosition(x: 28, y: 4), .solid)
        let expected = solve(open, from: open.center(0, 0), to: open.center(7, 0))
        let actual = solve(pebble, from: pebble.center(0, 0), to: pebble.center(7, 0))
        XCTAssertEqual(actual.status, .found)
        XCTAssertEqual(actual.path, expected.path)
        XCTAssertEqual(actual.totalCost, expected.totalCost)

        XCTAssertEqual(tileClass([(.solid, 40)]), .open)
        XCTAssertEqual(tileClass([(.solid, 41)]), .blocking)
    }

    func testTileClassIsMostExpensiveOpenCell() {
        XCTAssertEqual(tileClass([(.water, 1)]), .liquid)
        XCTAssertEqual(tileClass([(.water, 10), (.lava, 1)]), .damaging)
        XCTAssertEqual(tileClass([(.solid, 30), (.water, 10)]), .liquid)
        // A hazard read early does not hide a wall.
        XCTAssertEqual(tileClass([(.lava, 1), (.solid, 41)]), .blocking)
        XCTAssertEqual(tileClass([(.lava, 1), (.solid, 40)]), .damaging)

        for mode in CreatureSpecies.MovementMode.allCases {
            XCTAssertEqual(PathCostTable.table(for: mode), .standard)
        }
        XCTAssertEqual(PathTerrainClass.allCases.map(PathCostTable.standard.tileCost), [1, 3, 10, nil])
    }

    func testTerrainClassAgreesWithBlocksCharacter() {
        for material in Material.allCases {
            XCTAssertEqual(PathTerrainClass(material) == .blocking, material.blocksCharacter,
                           "\(material)")
        }
    }

    func testClassificationExpiresAfterItsLifetime() {
        var terrain = FixtureTerrain(tilesWide: 65, tilesHigh: 1)
        var grid = NavigationGrid(origin: terrain.origin, cellWidth: terrain.cellWidth, cellHeight: 8)
        for tile in [0, 5, 63, 64] {
            XCTAssertEqual(grid.terrain(ofTile: tile, tick: 1, materialAt: terrain.materialAt), .open)
        }
        terrain.fillTiles(x: 0, y: 0, w: 65, h: 1, .solid)

        // Lifetime 64 plus the low six bits of the index: 64 to 127 ticks.
        for (tile, lifetime) in [(0, 64), (5, 69), (63, 127), (64, 64)] {
            let expiry = UInt64(1 + lifetime)
            XCTAssertEqual(grid.terrain(ofTile: tile, tick: expiry - 1, materialAt: terrain.materialAt), .open,
                           "tile \(tile)")
            XCTAssertEqual(grid.terrain(ofTile: tile, tick: expiry, materialAt: terrain.materialAt), .blocking,
                           "tile \(tile)")
        }
    }

    func testNoDiagonalBetweenDiagonallyAdjacentWalls() throws {
        var terrain = FixtureTerrain(tilesWide: 10, tilesHigh: 10)
        terrain.fillTiles(x: 5, y: 4, .solid)
        terrain.fillTiles(x: 4, y: 5, .solid)
        let result = solve(terrain, from: terrain.center(4, 4), to: terrain.center(5, 5))

        XCTAssertEqual(result.status, .found)
        let path = try XCTUnwrap(result.path)
        XCTAssertGreaterThan(path.count, 2)
        assertWalkable(path, in: terrain)
    }

    func testWallStartAndGoalTilesAreAdmitted() {
        var terrain = FixtureTerrain(tilesWide: 8, tilesHigh: 1)
        terrain.fillTiles(x: 0, y: 0, .solid)
        terrain.fillTiles(x: 4, y: 0, .solid)
        let result = solve(terrain, from: terrain.center(0, 0), to: terrain.center(4, 0))

        XCTAssertEqual(result.status, .found)
        XCTAssertEqual(result.path, (0...4).map { terrain.center($0, 0) })
        XCTAssertEqual(result.totalCost, 4000)
    }

    // MARK: - Determinism, cap and scheduling

    func testDeterministicAcrossRunsAndReversedBatch() {
        var random = SplitMix64(seed: 7)
        func next(_ bound: Int) -> Int { Int(random.next() % UInt64(bound)) }

        var terrain = FixtureTerrain(tilesWide: 64, tilesHigh: 32)
        for (material, blobs) in [(Material.solid, 220), (.water, 40), (.lava, 30)] {
            for _ in 0..<blobs {
                let left = next(terrain.cellWidth)
                let bottom = next(terrain.cellHeight)
                for y in bottom..<min(bottom + 4 + next(24), terrain.cellHeight) {
                    for x in left..<min(left + 4 + next(24), terrain.cellWidth) {
                        terrain.set(CellPosition(x: x, y: y), material)
                    }
                }
            }
        }
        let requests = (1...30).map { id in
            request(UInt64(id),
                    from: CellPosition(x: next(terrain.cellWidth), y: next(terrain.cellHeight)),
                    to: CellPosition(x: next(terrain.cellWidth), y: next(terrain.cellHeight)))
        }

        var first = terrain.pathfinder(cap: 500)
        var second = terrain.pathfinder(cap: 500)
        var reversed = terrain.pathfinder(cap: 500)
        var finished: [UInt64: PathResult.Status] = [:]
        var capBound = false
        var tick: UInt64 = 0
        while finished.count < requests.count && tick < 2000 {
            tick += 1
            let results = first.step(tick: tick, requests: requests, materialAt: terrain.materialAt)
            XCTAssertEqual(results, second.step(tick: tick, requests: requests,
                                                materialAt: terrain.materialAt))
            XCTAssertEqual(results, reversed.step(tick: tick, requests: requests.reversed(),
                                                  materialAt: terrain.materialAt))
            XCTAssertEqual(first.expandedNodesLastStep, second.expandedNodesLastStep)
            XCTAssertEqual(first.expandedNodesLastStep, reversed.expandedNodesLastStep)
            capBound = capBound || first.expandedNodesLastStep == 500
            for result in results where result.status != .searching {
                finished[result.requesterId] = result.status
            }
        }
        XCTAssertEqual(finished.count, requests.count)
        XCTAssertGreaterThanOrEqual(finished.values.filter { $0 == .found }.count, 10)
        XCTAssertTrue(capBound)
    }

    func testCapHoldsAndCappedMatchesUncapped() {
        let maze = serpentineMaze()
        let uncapped = uncappedMazeResults(maze)
        var pathfinder = maze.pathfinder(cap: 2000)
        var pending = mazeRequests(maze)
        var tick: UInt64 = 0
        while !pending.isEmpty && tick < 400 {
            tick += 1
            let results = pathfinder.step(tick: tick, requests: pending, materialAt: maze.materialAt)
            XCTAssertLessThanOrEqual(pathfinder.expandedNodesLastStep, 2000)
            for result in results where result.status == .found {
                XCTAssertEqual(result, uncapped[result.requesterId])
                pending.removeAll { $0.requesterId == result.requesterId }
            }
        }
        XCTAssertTrue(pending.isEmpty, "\(pending.count) searches never finished")
        XCTAssertGreaterThan(tick, 1)
    }

    func testCapAndFairnessWithEveryTickResubmission() {
        let maze = serpentineMaze()
        let uncapped = uncappedMazeResults(maze)
        let requests = mazeRequests(maze)
        var pathfinder = maze.pathfinder(cap: 2000)
        var found = Set<UInt64>()
        var tick: UInt64 = 0
        var lastTick: UInt64 = 400
        while tick < lastTick {
            tick += 1
            let results = pathfinder.step(tick: tick, requests: requests, materialAt: maze.materialAt)
            XCTAssertLessThanOrEqual(pathfinder.expandedNodesLastStep, 2000)
            for result in results where result.status == .found {
                XCTAssertEqual(result, uncapped[result.requesterId])
                found.insert(result.requesterId)
            }
            if found.count == requests.count && lastTick == 400 {
                lastTick = min(400, max(17, tick + 8))
            }
        }
        XCTAssertEqual(found.count, requests.count)
    }

    func testAlternatingSharedGoalServesEveryRequester() {
        let maze = serpentineMaze()
        let uncappedNodes = uncappedMazeResults(maze).values.reduce(0) { $0 + $1.expandedNodes }
        var pathfinder = maze.pathfinder(cap: 2000)
        var found = Set<UInt64>()
        var tick: UInt64 = 0
        while found.count < 50 && tick < 200 {
            tick += 1
            let goal = ((tick - 1) / 8).isMultiple(of: 2) ? maze.center(1, 1) : maze.center(62, 1)
            let results = pathfinder.step(tick: tick, requests: mazeRequests(maze, goal: goal),
                                          materialAt: maze.materialAt)
            XCTAssertLessThanOrEqual(pathfinder.expandedNodesLastStep, 2000)
            for result in results where result.status == .found {
                XCTAssertEqual(result.path?.last, goal)
                found.insert(result.requesterId)
            }
        }
        XCTAssertEqual(found.count, 50)
        print("PathfinderStarvation: last requester found at tick \(tick), "
              + "uncapped maze nodes \(uncappedNodes)")
    }

    func testReuseWindowAddsZeroNodesThenSearchesAgain() {
        let terrain = gapWall()
        let goal = terrain.center(13, 1)
        let original = request(1, from: terrain.center(2, 1), to: goal)
        var pathfinder = terrain.pathfinder(cap: 2000)
        let found = pathfinder.step(tick: 1, requests: [original], materialAt: terrain.materialAt)
        XCTAssertEqual(found[0].status, .found)

        let moved = request(1, from: CellPosition(x: 16, y: 15), to: CellPosition(x: 111, y: 8))
        for tick in UInt64(2)...8 {
            let reused = pathfinder.step(tick: tick, requests: [moved], materialAt: terrain.materialAt)
            XCTAssertEqual(pathfinder.expandedNodesLastStep, 0, "tick \(tick)")
            XCTAssertEqual(reused, found)
        }
        _ = pathfinder.step(tick: 9, requests: [moved], materialAt: terrain.materialAt)
        XCTAssertGreaterThan(pathfinder.expandedNodesLastStep, 0)

        var changed = terrain.pathfinder(cap: 2000)
        _ = changed.step(tick: 1, requests: [original], materialAt: terrain.materialAt)
        _ = changed.step(tick: 2,
                         requests: [request(1, from: original.start, to: terrain.center(13, 2))],
                         materialAt: terrain.materialAt)
        XCTAssertGreaterThan(changed.expandedNodesLastStep, 0)
    }

    func testGoalChangeDropsFinishedResult() throws {
        let terrain = gapWall()
        let first = request(1, from: terrain.center(2, 1), to: terrain.center(13, 1))
        let second = request(1, from: terrain.center(2, 1), to: terrain.center(13, 6))
        var pathfinder = terrain.pathfinder(cap: 5)
        var tick: UInt64 = 0
        var result: PathResult
        repeat {
            tick += 1
            result = pathfinder.step(tick: tick, requests: [first], materialAt: terrain.materialAt)[0]
        } while result.status == .searching && tick < 200
        XCTAssertEqual(result.status, .found)
        let oldPath = try XCTUnwrap(result.path)

        for offset in UInt64(1)...2 {
            let next = pathfinder.step(tick: tick + offset, requests: [second],
                                       materialAt: terrain.materialAt)[0]
            XCTAssertEqual(next.status, .searching)
            XCTAssertNotEqual(next.path, oldPath)
            XCTAssertLessThanOrEqual(next.expandedNodes, Int(offset) * 5)
        }
    }

    func testResumeKeepsSearchWhenStartMovesAndRestartsOnGoalChange() {
        let terrain = gapWall()
        let original = request(1, from: terrain.center(2, 1), to: terrain.center(13, 1))
        let moved = request(1, from: terrain.center(3, 2), to: terrain.center(13, 1))
        let uncapped = solve(terrain, [original])[0]

        var pathfinder = terrain.pathfinder(cap: 10)
        var result = pathfinder.step(tick: 1, requests: [original], materialAt: terrain.materialAt)[0]
        XCTAssertEqual(result.expandedNodes, 10)
        var tick: UInt64 = 1
        while result.status == .searching && tick < 100 {
            tick += 1
            result = pathfinder.step(tick: tick, requests: [moved], materialAt: terrain.materialAt)[0]
            if tick == 2 { XCTAssertEqual(result.expandedNodes, 20) }
        }
        XCTAssertEqual(result, uncapped)

        var changed = terrain.pathfinder(cap: 10)
        _ = changed.step(tick: 1, requests: [original], materialAt: terrain.materialAt)
        let restarted = changed.step(
            tick: 2, requests: [request(1, from: original.start, to: terrain.center(13, 2))],
            materialAt: terrain.materialAt)[0]
        XCTAssertEqual(restarted.status, .searching)
        XCTAssertLessThanOrEqual(restarted.expandedNodes, 10)

        var absent = terrain.pathfinder(cap: 10)
        _ = absent.step(tick: 1, requests: [original], materialAt: terrain.materialAt)
        XCTAssertTrue(absent.step(tick: 2, requests: [], materialAt: terrain.materialAt).isEmpty)
        let again = absent.step(tick: 3, requests: [original], materialAt: terrain.materialAt)[0]
        XCTAssertEqual(again.expandedNodes, 10)
    }

    func testOlderSearchIsServedFirst() {
        let terrain = gapWall()
        let older = request(2, from: terrain.center(2, 1), to: terrain.center(13, 1))
        let newer = request(1, from: terrain.center(2, 2), to: terrain.center(13, 1))
        var pathfinder = terrain.pathfinder(cap: 10)
        _ = pathfinder.step(tick: 1, requests: [older], materialAt: terrain.materialAt)

        let results = pathfinder.step(tick: 2, requests: [older, newer], materialAt: terrain.materialAt)
        XCTAssertEqual(results.map(\.requesterId), [1, 2])
        XCTAssertEqual(results.map(\.expandedNodes), [0, 20])
        XCTAssertNil(results[0].path)
        XCTAssertEqual(results[0].status, .searching)
    }

    func testGoalChangeKeepsWaitingPlace() {
        var terrain = FixtureTerrain(tilesWide: 64, tilesHigh: 2, fill: .solid)
        terrain.fillTiles(x: 0, y: 0, w: 64, h: 1, .empty)
        let older = request(2, from: terrain.center(0, 0), to: terrain.center(63, 0))
        let newer = request(1, from: terrain.center(63, 0), to: terrain.center(0, 0))
        let changed = request(2, from: terrain.center(0, 0), to: terrain.center(40, 0))
        var pathfinder = terrain.pathfinder(cap: 10)
        _ = pathfinder.step(tick: 1, requests: [older], materialAt: terrain.materialAt)
        _ = pathfinder.step(tick: 2, requests: [older, newer], materialAt: terrain.materialAt)

        let results = pathfinder.step(tick: 3, requests: [changed, newer], materialAt: terrain.materialAt)
        XCTAssertEqual(results.map(\.expandedNodes), [0, 10])
    }

    /// One row of 64 open tiles in rock, so a search between its ends expands
    /// one node per tile.
    private func longCorridor() -> FixtureTerrain {
        var terrain = FixtureTerrain(tilesWide: 64, tilesHigh: 2, fill: .solid)
        terrain.fillTiles(x: 0, y: 0, w: 64, h: 1, .empty)
        return terrain
    }

    func testOutOfRegionRequestLosesSearchAndWaitingPlace() {
        let terrain = longCorridor()
        let waiting = request(1, from: terrain.center(0, 0), to: terrain.center(63, 0))
        let other = request(2, from: terrain.center(63, 0), to: terrain.center(0, 0))
        let outside = CellPosition(x: -1, y: 4)

        for invalid in [request(1, from: outside, to: waiting.goal),
                        request(1, from: waiting.start, to: outside)] {
            var pathfinder = terrain.pathfinder(cap: 10)
            _ = pathfinder.step(tick: 1, requests: [waiting], materialAt: terrain.materialAt)
            let before = pathfinder.step(tick: 2, requests: [waiting, other],
                                         materialAt: terrain.materialAt)
            XCTAssertEqual(before.map(\.expandedNodes), [20, 0])

            let gone = pathfinder.step(tick: 3, requests: [invalid, other],
                                       materialAt: terrain.materialAt)
            XCTAssertEqual(gone.map(\.status), [.unreachable, .searching])
            XCTAssertEqual(gone.map(\.expandedNodes), [0, 10])

            // Requester 2 is now the older one, despite its higher id.
            let back = pathfinder.step(tick: 4, requests: [waiting, other],
                                       materialAt: terrain.materialAt)
            XCTAssertEqual(back.map(\.status), [.searching, .searching])
            XCTAssertEqual(back.map(\.expandedNodes), [0, 20])
            XCTAssertNil(back[0].path)
        }
    }

    func testRestartAfterReuseWindowQueuesBehindWaitingSearches() {
        let terrain = longCorridor()
        let short = request(1, from: terrain.center(0, 0), to: terrain.center(3, 0))
        let long = request(2, from: terrain.center(63, 0), to: terrain.center(0, 0))
        var pathfinder = terrain.pathfinder(cap: 5)
        let first = pathfinder.step(tick: 1, requests: [short], materialAt: terrain.materialAt)[0]
        XCTAssertEqual(first.status, .found)
        XCTAssertEqual(first.expandedNodes, 4)

        for tick in UInt64(2)...8 {
            let results = pathfinder.step(tick: tick, requests: [short, long],
                                          materialAt: terrain.materialAt)
            XCTAssertEqual(results[0], first, "tick \(tick)")
            XCTAssertEqual(results[1].expandedNodes, 5 * Int(tick - 1), "tick \(tick)")
        }

        let expired = pathfinder.step(tick: 9, requests: [short, long], materialAt: terrain.materialAt)
        XCTAssertEqual(expired.map(\.status), [.searching, .searching])
        XCTAssertEqual(expired.map(\.expandedNodes), [0, 40])
    }

    func testShortSearchReadsOnlyTheTilesItTouches() {
        let terrain = FixtureTerrain(tilesWide: 128, tilesHigh: 64)
        var reads = 0
        var cells = Set<Int>()
        var tiles = Set<Int>()
        var pathfinder = terrain.pathfinder()
        let result = pathfinder.step(
            tick: 1, requests: [request(1, from: terrain.center(10, 10), to: terrain.center(13, 10))],
            materialAt: { cell in
                reads += 1
                cells.insert(cell.y * terrain.cellWidth + cell.x)
                tiles.insert(cell.y / FixtureTerrain.edge * 128 + cell.x / FixtureTerrain.edge)
                return terrain.materialAt(cell)
            })[0]

        XCTAssertEqual(result.status, .found)
        XCTAssertGreaterThan(reads, 0)
        // The goal pop expands no neighbours; each other node touches at most eight.
        XCTAssertLessThanOrEqual(tiles.count, 8 * (result.expandedNodes - 1))
        XCTAssertLessThanOrEqual(reads, 64 * tiles.count)
        XCTAssertEqual(reads, cells.count, "a cell was read twice")
        XCTAssertLessThan(reads, terrain.cellWidth * terrain.cellHeight / 100)
    }

    // MARK: - Partial results and boundaries

    func testPartialResultIsBestPrefix() throws {
        var corridor = FixtureTerrain(tilesWide: 8, tilesHigh: 2, fill: .solid)
        corridor.fillTiles(x: 0, y: 0, w: 8, h: 1, .empty)
        corridor.set(corridor.center(2, 0), .lava)
        var capped = corridor.pathfinder(cap: 3)
        let exact = capped.step(tick: 1,
                                requests: [request(1, from: corridor.center(0, 0),
                                                   to: corridor.center(7, 0))],
                                materialAt: corridor.materialAt)[0]
        XCTAssertEqual(exact.status, .searching)
        XCTAssertEqual(exact.expandedNodes, 3)
        XCTAssertEqual(exact.path, (0...2).map { corridor.center($0, 0) })
        XCTAssertEqual(exact.totalCost, 11_000)

        let terrain = gapWall()
        let start = terrain.center(2, 1)
        let goal = terrain.center(13, 1)
        var pathfinder = terrain.pathfinder(cap: 20)
        let partial = pathfinder.step(tick: 1, requests: [request(1, from: start, to: goal)],
                                      materialAt: terrain.materialAt)[0]
        XCTAssertEqual(partial.status, .searching)
        let path = try XCTUnwrap(partial.path)
        XCTAssertEqual(path.first, start)
        assertWalkable(path, in: terrain)
        var cost = 0
        for (from, to) in zip(path, path.dropFirst()) {
            let base = from.x != to.x && from.y != to.y ? 1414 : 1000
            let tileCost = PathCostTable.standard.tileCost(terrain.terrainClass(ofTileContaining: to))
            cost += base * (try XCTUnwrap(tileCost))
        }
        XCTAssertEqual(partial.totalCost, cost)
        func heuristic(_ cell: CellPosition) -> Int {
            let dx = abs(cell.x - goal.x) / FixtureTerrain.edge
            let dy = abs(cell.y - goal.y) / FixtureTerrain.edge
            return 1000 * (max(dx, dy) - min(dx, dy)) + 1414 * min(dx, dy)
        }
        XCTAssertLessThan(heuristic(try XCTUnwrap(path.last)), heuristic(start))
    }

    func testBoundaries() throws {
        let terrain = gapWall()
        let inside = terrain.center(2, 1)
        for outside in [CellPosition(x: -1, y: 4), CellPosition(x: 128, y: 4),
                        CellPosition(x: 4, y: -1), CellPosition(x: 4, y: 64)] {
            for result in [solve(terrain, from: outside, to: inside),
                           solve(terrain, from: inside, to: outside)] {
                XCTAssertEqual(result.status, .unreachable)
                XCTAssertNil(result.path)
                XCTAssertEqual(result.expandedNodes, 0)
            }
        }

        let same = solve(terrain, from: inside, to: CellPosition(x: inside.x + 3, y: inside.y - 4))
        XCTAssertEqual(same.status, .found)
        XCTAssertEqual(same.path, [inside])
        XCTAssertEqual(same.totalCost, 0)
        XCTAssertEqual(same.expandedNodes, 1)

        var pathfinder = terrain.pathfinder()
        XCTAssertTrue(pathfinder.step(tick: 1, requests: [], materialAt: terrain.materialAt).isEmpty)
        XCTAssertEqual(pathfinder.expandedNodesLastStep, 0)

        var idle = terrain.pathfinder(cap: 0)
        let waiting = idle.step(tick: 1,
                                requests: [request(1, from: inside, to: terrain.center(13, 1))],
                                materialAt: terrain.materialAt)[0]
        XCTAssertEqual(waiting.status, .searching)
        XCTAssertNil(waiting.path)
        XCTAssertEqual(waiting.expandedNodes, 0)

        let shifted = gapWall(origin: CellPosition(x: -64, y: -32))
        var moved = shifted.pathfinder()
        let result = moved.step(tick: 1,
                                requests: [request(1, from: shifted.center(2, 1),
                                                   to: shifted.center(13, 1))],
                                materialAt: { cell in
                                    XCTAssertTrue(shifted.contains(cell), "read outside \(cell)")
                                    return shifted.materialAt(cell)
                                })[0]
        let expected = solve(terrain, from: inside, to: terrain.center(13, 1))
        XCTAssertEqual(result.path,
                       try XCTUnwrap(expected.path).map { CellPosition(x: $0.x - 64, y: $0.y - 32) })
        XCTAssertEqual(result.totalCost, expected.totalCost)
    }

    // MARK: - Timing

    func testSlowTierTimingOnGeneratedCave() throws {
        try skipUnlessSlowTier()
        let run = try CaveRun(seed: DailyWorld.seed)
        let simulation = run.simulation
        let extents = run.world.extents
        for value in [extents.minX, extents.minY, extents.width, extents.height] {
            XCTAssertTrue(value.isMultiple(of: NavigationGrid.tileEdge))
        }

        // Open cells of a fixed 32-cell lattice, fifty of them spread evenly.
        var open: [CellPosition] = []
        for y in stride(from: extents.minY + 16, through: extents.maxY, by: 32) {
            for x in stride(from: extents.minX + 16, through: extents.maxX, by: 32) {
                let cell = CellPosition(x: x, y: y)
                if !simulation.materialForGameplay(at: cell).blocksCharacter { open.append(cell) }
            }
        }
        XCTAssertGreaterThanOrEqual(open.count, 50)
        let requests = (0..<50).map { index in
            request(UInt64(index + 1), from: open[index * open.count / 50], to: run.character.position)
        }

        var pathfinder = Pathfinder(origin: CellPosition(x: extents.minX, y: extents.minY),
                                    cellWidth: extents.width, cellHeight: extents.height)
        var micros: [UInt64] = []
        var nodes: [Int] = []
        var found = Set<UInt64>()
        var unreachable = Set<UInt64>()
        for tick in UInt64(1)...200 {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let results = pathfinder.step(tick: tick, requests: requests,
                                          materialAt: { simulation.materialForGameplay(at: $0) })
            let elapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
            XCTAssertLessThanOrEqual(pathfinder.expandedNodesLastStep,
                                     Pathfinder.defaultMaxSearchNodesPerTick)
            if pathfinder.expandedNodesLastStep > 0 {
                micros.append(elapsed / 1_000)
                nodes.append(pathfinder.expandedNodesLastStep)
            }
            for result in results {
                if result.status == .found { found.insert(result.requesterId) }
                if result.status == .unreachable { unreachable.insert(result.requesterId) }
            }
        }

        XCTAssertGreaterThanOrEqual(micros.count, 40)
        XCTAssertGreaterThanOrEqual(found.count, 25)
        micros.sort()
        let p95 = micros[min(micros.count - 1, micros.count * 95 / 100)]
        print("PathfinderTiming: p50=\(micros[micros.count / 2])us p95=\(p95)us max=\(micros[micros.count - 1])us "
              + "sampledTicks=\(micros.count) meanNodes=\(nodes.reduce(0, +) / nodes.count) "
              + "maxNodes=\(nodes.max() ?? 0) found=\(found.count) unreachable=\(unreachable.count)")
    }
}

/// One suspendable A* search over a `NavigationGrid`.
struct PathSearch: Sendable {
    private static let orthogonalCost = 1000
    private static let diagonalCost = 1414
    private static let tileIndexBits = 24
    private static let unseen = Int32.max
    private static let noTile: Int32 = -1
    /// Expansion order of the eight neighbours; the first to reach a tile keeps
    /// it on equal cost.
    private static let neighbourOffsets: [(x: Int, y: Int)] = [
        (1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1), (1, -1), (-1, -1),
    ]

    let startTile: Int
    let goalTile: Int
    let costLimit: Int
    let costTable: PathCostTable
    private(set) var expandedNodes = 0
    private(set) var outcome = PathResult.Status.searching
    // Allocated on the first expansion, so a queued search costs nothing.
    private var costs: [Int32] = []
    private var parents: [Int32] = []
    private var closed: [Bool] = []
    /// Binary min-heap of `f << 24 | tile`: lowest f first, then lowest tile.
    private var openHeap: [UInt64] = []
    /// The expanded tile nearest the goal by heuristic, then lowest index.
    private var bestTile: Int?
    private var bestHeuristic = Int.max

    init(startTile: Int, goalTile: Int, costLimit: Int, costTable: PathCostTable) {
        self.startTile = startTile
        self.goalTile = goalTile
        self.costLimit = costLimit
        self.costTable = costTable
    }

    /// Expands at most `budget` nodes and returns the number used.
    mutating func expand(budget: Int, grid: inout NavigationGrid, tick: UInt64,
                         materialAt: (CellPosition) -> Material) -> Int {
        guard budget > 0, outcome == .searching else { return 0 }
        if costs.isEmpty { begin(grid: grid) }
        var used = 0
        while outcome == .searching {
            guard !openHeap.isEmpty else {
                outcome = .unreachable
                break
            }
            guard used < budget else { break }
            let key = pop()
            let tile = Int(key & (1 << Self.tileIndexBits - 1))
            let estimate = heuristic(from: tile, grid: grid)
            // A tile pushed again with a lower cost leaves its old entry behind.
            if closed[tile] || Int(key >> Self.tileIndexBits) > Int(costs[tile]) + estimate { continue }
            closed[tile] = true
            used += 1
            expandedNodes += 1
            if estimate < bestHeuristic || (estimate == bestHeuristic && tile < bestTile ?? Int.max) {
                bestTile = tile
                bestHeuristic = estimate
            }
            if tile == goalTile {
                outcome = .found
            } else {
                relaxNeighbours(of: tile, grid: &grid, tick: tick, materialAt: materialAt)
            }
        }
        return used
    }

    func result(requesterId: UInt64, grid: NavigationGrid) -> PathResult {
        let end: Int?
        switch outcome {
        case .found: end = goalTile
        case .searching: end = bestTile
        case .unreachable: end = nil
        }
        guard let end else {
            return PathResult(requesterId: requesterId, status: outcome, path: nil, totalCost: 0,
                              expandedNodes: expandedNodes)
        }
        var path: [CellPosition] = []
        var tile = end
        while true {
            path.append(grid.tileCenter(tile))
            if tile == startTile { break }
            tile = Int(parents[tile])
        }
        path.reverse()
        return PathResult(requesterId: requesterId, status: outcome, path: path,
                          totalCost: Int(costs[end]), expandedNodes: expandedNodes)
    }

    private mutating func begin(grid: NavigationGrid) {
        costs = [Int32](repeating: Self.unseen, count: grid.tileCount)
        parents = [Int32](repeating: Self.noTile, count: grid.tileCount)
        closed = [Bool](repeating: false, count: grid.tileCount)
        let estimate = heuristic(from: startTile, grid: grid)
        guard estimate <= costLimit else { return }
        costs[startTile] = 0
        push(tile: startTile, total: estimate)
    }

    private mutating func relaxNeighbours(of tile: Int, grid: inout NavigationGrid, tick: UInt64,
                                          materialAt: (CellPosition) -> Material) {
        let width = grid.tilesWide
        let x = tile % width
        let y = tile / width
        let cost = Int(costs[tile])
        for offset in Self.neighbourOffsets {
            let nextX = x + offset.x
            let nextY = y + offset.y
            guard nextX >= 0, nextY >= 0, nextX < width, nextY < grid.tilesHigh else { continue }
            let next = nextY * width + nextX
            if closed[next] { continue }
            let terrain = grid.terrain(ofTile: next, tick: tick, materialAt: materialAt)
            // The goal tile is entered even when it is a wall.
            guard let tileCost = costTable.tileCost(terrain) ?? (next == goalTile ? 1 : nil) else {
                continue
            }
            let isDiagonal = offset.x != 0 && offset.y != 0
            if isDiagonal,
               grid.terrain(ofTile: y * width + nextX, tick: tick, materialAt: materialAt) == .blocking
                || grid.terrain(ofTile: nextY * width + x, tick: tick, materialAt: materialAt) == .blocking {
                continue
            }
            let nextCost = cost + (isDiagonal ? Self.diagonalCost : Self.orthogonalCost) * tileCost
            guard nextCost < costs[next] else { continue }
            let total = nextCost + heuristic(from: next, grid: grid)
            guard total <= costLimit else { continue }
            costs[next] = Int32(nextCost)
            parents[next] = Int32(tile)
            push(tile: next, total: total)
        }
    }

    /// Octile distance at the cheapest tile cost, so it never overestimates.
    private func heuristic(from tile: Int, grid: NavigationGrid) -> Int {
        let dx = abs(tile % grid.tilesWide - goalTile % grid.tilesWide)
        let dy = abs(tile / grid.tilesWide - goalTile / grid.tilesWide)
        return Self.orthogonalCost * (max(dx, dy) - min(dx, dy)) + Self.diagonalCost * min(dx, dy)
    }

    private mutating func push(tile: Int, total: Int) {
        let key = UInt64(total) << Self.tileIndexBits | UInt64(tile)
        var index = openHeap.count
        openHeap.append(key)
        while index > 0 {
            let above = (index - 1) / 2
            if openHeap[above] <= key { break }
            openHeap[index] = openHeap[above]
            index = above
        }
        openHeap[index] = key
    }

    private mutating func pop() -> UInt64 {
        let top = openHeap[0]
        let last = openHeap.removeLast()
        let count = openHeap.count
        guard count > 0 else { return top }
        var index = 0
        while true {
            var child = 2 * index + 1
            if child >= count { break }
            if child + 1 < count && openHeap[child + 1] < openHeap[child] { child += 1 }
            if openHeap[child] >= last { break }
            openHeap[index] = openHeap[child]
            index = child
        }
        openHeap[index] = last
        return top
    }
}

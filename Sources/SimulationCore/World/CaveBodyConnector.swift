/// Searches over a cave grid for the ways a body can take and the shortest carve
/// that joins two places. Cells are flat indices (`gy * width + gx`), a body is
/// named by its bottom-left cell and moves one cell at a time in four directions,
/// and the grid's border must be solid.
struct CaveBodyConnector {
    let generator: CaveWorldGenerator
    let width: Int
    let height: Int

    init(generator: CaveWorldGenerator) {
        self.generator = generator
        width = generator.size.width
        height = generator.size.height
    }

    /// The cells and body positions a search reached: `order` lists them in
    /// visiting order, `visited` is indexed by cell.
    struct Reach {
        let order: [Int]
        let visited: [Bool]
    }

    // MARK: - Shaft exit

    /// Opens a way for the body from the spawn to the largest part of the
    /// cave it can move in, by the fewest carved positions. The template takes any
    /// opening two rows tall as the end of its shaft, which can be too low for a
    /// body to leave. Changes no `keepOut`, border, protected or danger-adjacent
    /// cell.
    func openShaftExit(grid: inout [[Material]], spawn: (Int, Int), keepOut: Set<Int>) -> ShaftExit {
        let open = openCells(grid)
        let free = boxes(in: open, width: FixtureCharacter.width, height: FixtureCharacter.height)
        let spawnKey = spawn.1 * width + spawn.0
        guard free[spawnKey] else { return .spawnBlocked }

        let (part, largest) = largestPart(of: free)
        // Searched from the spawn itself, so the path is the whole way out.
        var atSpawn = [Bool](repeating: false, count: free.count)
        atSpawn[spawnKey] = true
        let fromSpawn = Reach(order: [spawnKey], visited: atSpawn)
        if part[spawnKey] == largest {
            let wayDown = connector(from: fromSpawn, through: free, free: free, to: { $0 == largest }) ?? []
            return .alreadyOpen(route: cells(sweptBy: [spawnKey] + wayDown))
        }

        var keptOut = [Bool](repeating: false, count: width * height)
        for key in keepOut { keptOut[key] = true }
        let carvable = carvableCells(grid, keptOut: keptOut)
        let passable = boxes(in: zip(open, carvable).map { $0 || $1 }, width: FixtureCharacter.width,
                             height: FixtureCharacter.height)
        guard let path = connector(from: fromSpawn, through: passable, free: free,
                                   to: { part[$0] == largest }) else { return .noRoute }
        let route = cells(sweptBy: [spawnKey] + path)
        let carved = route.filter { grid[$0 / width][$0 % width] != .empty }
        for key in carved { grid[key / width][key % width] = .empty }
        return .carved(cells: carved, route: route)
    }

    /// Names each position by the lowest one of its part, and gives the name of
    /// the largest part, of equally large ones the lowest. Stops once no part
    /// still to come can be larger; positions it did not get to are -1.
    private func largestPart(of free: [Bool]) -> (part: [Int], largest: Int) {
        var part = [Int](repeating: -1, count: free.count)
        var unnamed = free.count { $0 }
        var largest = -1
        var largestCount = 0
        for start in free.indices where free[start] && part[start] < 0 {
            part[start] = start
            var order = [start]
            var head = 0
            while head < order.count {
                let current = order[head]
                head += 1
                for step in [1, -1, width, -width] where free[current + step] && part[current + step] < 0 {
                    part[current + step] = start
                    order.append(current + step)
                }
            }
            if order.count > largestCount { (largest, largestCount) = (start, order.count) }
            unnamed -= order.count
            if largestCount >= unnamed { break }
        }
        return (part, largest)
    }

    /// Every cell the body covers at the given positions.
    private func cells(sweptBy positions: [Int]) -> Set<Int> {
        var cells = Set<Int>()
        for position in positions {
            for row in 0..<FixtureCharacter.height {
                for column in 0..<FixtureCharacter.width { cells.insert(position + row * width + column) }
            }
        }
        return cells
    }

    // MARK: - Searches

    func openCells(_ grid: [[Material]]) -> [Bool] {
        grid.flatMap { row in row.map { $0 == .empty } }
    }

    /// Cells a connector may carve: not the border, a kept-out cell, a
    /// cell the generator's repairs protect, or a neighbour of a dangerous one.
    func carvableCells(_ grid: [[Material]], keptOut: [Bool]) -> [Bool] {
        var carvable = [Bool](repeating: false, count: width * height)
        for gy in 1..<(height - 1) {
            for gx in 1..<(width - 1) {
                carvable[gy * width + gx] = !keptOut[gy * width + gx]
                    && !generator.isProtected(grid, gx, gy, width: width, height: height)
            }
        }
        for gy in 1..<(height - 1) {
            for gx in 1..<(width - 1) where CaveWorldGenerator.dangerous.contains(grid[gy][gx]) {
                for row in (gy - 1)...(gy + 1) {
                    for column in (gx - 1)...(gx + 1) { carvable[row * width + column] = false }
                }
            }
        }
        return carvable
    }

    /// For every cell, whether a box with that bottom-left cell lies in the
    /// grid and covers only `allowed` cells.
    func boxes(in allowed: [Bool], width boxWidth: Int, height boxHeight: Int) -> [Bool] {
        let stride = width + 1
        var refused = [Int32](repeating: 0, count: stride * (height + 1))
        for gy in 0..<height {
            var inRow: Int32 = 0
            for gx in 0..<width {
                if !allowed[gy * width + gx] { inRow += 1 }
                refused[(gy + 1) * stride + gx + 1] = refused[gy * stride + gx + 1] + inRow
            }
        }
        var fits = [Bool](repeating: false, count: width * height)
        for gy in 0...(height - boxHeight) {
            for gx in 0...(width - boxWidth) {
                let bottom = gy * stride + gx
                let top = bottom + boxHeight * stride
                fits[gy * width + gx] = refused[top + boxWidth] - refused[top]
                    == refused[bottom + boxWidth] - refused[bottom]
            }
        }
        return fits
    }

    /// Breadth-first flood over passable positions. The border is never
    /// passable, so neighbours of a visited position are inside the grid.
    func reach(from start: Int, through passable: [Bool]) -> Reach {
        var visited = [Bool](repeating: false, count: passable.count)
        guard passable[start] else { return Reach(order: [], visited: visited) }
        visited[start] = true
        var order = [start]
        var head = 0
        while head < order.count {
            let current = order[head]
            head += 1
            for step in [1, -1, width, -width] where passable[current + step] && !visited[current + step] {
                visited[current + step] = true
                order.append(current + step)
            }
        }
        return Reach(order: order, visited: visited)
    }

    /// The chain of passable positions from a reached one to a target that
    /// enters the fewest positions outside `free`, in walking order and without
    /// the reached start; nil when none. Preferring open space over a short cut
    /// keeps a connector from digging one deep straight shaft.
    func connector(from reached: Reach, through passable: [Bool], free: [Bool],
                   to isTarget: (Int) -> Bool) -> [Int]? {
        var visited = reached.visited
        var parent = [Int](repeating: -1, count: passable.count)
        // Positions at the current cost, and those that cost one more. A step's
        // cost depends only on where it leads, so the first discovery is cheapest.
        var queue = reached.order
        var later: [Int] = []
        while !queue.isEmpty {
            var head = 0
            while head < queue.count {
                let current = queue[head]
                head += 1
                if isTarget(current) {
                    var path = [current]
                    while let last = path.last, parent[last] >= 0 { path.append(parent[last]) }
                    return path.dropLast().reversed()
                }
                for step in [1, -1, width, -width] where passable[current + step] && !visited[current + step] {
                    let next = current + step
                    visited[next] = true
                    parent[next] = current
                    if free[next] { queue.append(next) } else { later.append(next) }
                }
            }
            queue = later
            later = []
        }
        return nil
    }
}

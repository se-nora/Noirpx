/// Stamps one `BossArena` into a finished cave grid and keeps the level
/// playable around it: a character body can walk or fly from the spawn to the
/// door, and the goal stays connected to the spawn. Deterministic from the
/// generator's coordinate hash. Grid cells are flat indices (`gy * width + gx`);
/// the grid's border must be solid.
struct BossArenaPlacer {
    private static let salt = 0xB055A7
    /// Hashed columns tried before the raster scan.
    private static let hashedAttempts = 64
    private static let scanStep = 1
    /// Columns kept between the arena and each side border.
    private static let borderClearance = 8
    /// The arena stays this far (Chebyshev) from the goal.
    private static let goalClearance = 6

    let generator: CaveWorldGenerator
    private let width: Int
    private let height: Int
    /// Grid row of the arena's bottom edge: the exit well's feet row is the
    /// exit band row.
    private let originRow: Int

    init(generator: CaveWorldGenerator) {
        self.generator = generator
        width = generator.size.width
        height = generator.size.height
        originRow = height / CaveRun.completionBandFraction - BossArena.wallThickness
    }

    private struct Candidate {
        let column: Int
        let mirrored: Bool
    }

    /// The cells and body positions a search reached: `order` lists them in
    /// visiting order, `visited` is indexed by cell.
    private struct Reach {
        let order: [Int]
        let visited: [Bool]
    }

    /// Places the arena at the first candidate that keeps the level playable
    /// and touches no `excluded` cell. Pools that seal the spawn off from every
    /// candidate become rock first. Returns nil, with the grid unchanged, when
    /// the world is too small or no candidate works.
    func place(grid: inout [[Material]], spawn: (Int, Int), goal: (Int, Int),
               excluded: [Set<Int>]) -> BossArena? {
        guard width >= BossArena.minimumWorldWidth, height >= BossArena.minimumWorldHeight else { return nil }
        var keptOut = [Bool](repeating: false, count: width * height)
        for cells in excluded {
            for key in cells { keptOut[key] = true }
        }
        for gy in max(0, goal.1 - Self.goalClearance)...min(height - 1, goal.1 + Self.goalClearance) {
            for gx in max(0, goal.0 - Self.goalClearance)...min(width - 1, goal.0 + Self.goalClearance) {
                keptOut[gy * width + gx] = true
            }
        }
        let candidates = candidates(keptOut: keptOut)
        guard !candidates.isEmpty else { return nil }
        var unsealed = grid
        var open = openCells(unsealed)
        var carvable = carvableCells(unsealed, keptOut: keptOut)
        var connectable: [Candidate] = []
        while true {
            // Stamping an arena opens no other way to its door, so a candidate
            // that cannot be connected here cannot be connected at all.
            let bodies = reach(from: spawn.1 * width + spawn.0,
                               through: boxes(in: zip(open, carvable).map { $0 || $1 },
                                              width: FixtureCharacter.width, height: FixtureCharacter.height))
            connectable = candidates.filter { doorApproaches(of: arena(at: $0)).contains { bodies.visited[$0] } }
            guard connectable.isEmpty else { break }
            guard fillPools(around: bodies, in: &unsealed, open: open, carvable: carvable, keptOut: keptOut) else {
                return nil
            }
            open = openCells(unsealed)
            carvable = carvableCells(unsealed, keptOut: keptOut)
        }
        for candidate in connectable {
            if let (arena, stamped) = stamp(candidate, on: unsealed, open: open, carvable: carvable,
                                            spawn: spawn, goal: goal) {
                grid = stamped
                return arena
            }
        }
        return nil
    }

    /// False when a way open in `before` is closed in `after`: open cells from
    /// the spawn to the goal, or a character body from the spawn to the goal or
    /// into the arena door.
    func keepsRoutes(before: [[Material]], after: [[Material]], spawn: (Int, Int), goal: (Int, Int),
                     arena: BossArena?) -> Bool {
        let had = routes(before, spawn: spawn, goal: goal, arena: arena)
        let has = routes(after, spawn: spawn, goal: goal, arena: arena)
        return zip(had, has).allSatisfy { !$0 || $1 }
    }

    /// Which of the `keepsRoutes` ways the grid has: cell, body, door.
    private func routes(_ grid: [[Material]], spawn: (Int, Int), goal: (Int, Int),
                        arena: BossArena?) -> [Bool] {
        let open = openCells(grid)
        let spawnKey = spawn.1 * width + spawn.0
        let cellRoute = reach(from: spawnKey, through: open).visited[goal.1 * width + goal.0]

        let bodyWidth = FixtureCharacter.width
        let bodyHeight = FixtureCharacter.height
        // No body fits between the borders of a smaller grid.
        guard width >= bodyWidth + 2, height >= bodyHeight + 2 else { return [cellRoute, false, false] }
        let bodies = reach(from: spawnKey, through: boxes(in: open, width: bodyWidth, height: bodyHeight))
        // The body covers the goal or a cell orthogonally beside it.
        let bodyRoute = bodies.order.contains { corner in
            let dx = goal.0 - corner % width
            let dy = goal.1 - corner / width
            let inColumns = (0..<bodyWidth).contains(dx)
            let inRows = (0..<bodyHeight).contains(dy)
            return (inColumns && (-1...bodyHeight).contains(dy)) || (inRows && (-1...bodyWidth).contains(dx))
        }
        let doorRoute = arena.map {
            bodies.visited[key($0.bodyOrigin(column: BossArena.wallThickness, row: BossArena.mainFloorRow,
                                             bodyWidth: bodyWidth))]
        } ?? false
        return [cellRoute, bodyRoute, doorRoute]
    }

    /// Hashed columns, then a raster scan with both mirrors; only columns where
    /// the outer rect holds no kept-out cell.
    private func candidates(keptOut: [Bool]) -> [Candidate] {
        let first = 1 + Self.borderClearance
        let last = width - 1 - Self.borderClearance - BossArena.width
        let rows = originRow..<(originRow + BossArena.height)
        var blockedBefore = [0]
        for gx in 0..<width {
            let blocked = rows.contains { keptOut[$0 * width + gx] }
            blockedBefore.append(blockedBefore[gx] + (blocked ? 1 : 0))
        }
        var candidates: [Candidate] = []
        for attempt in 0..<Self.hashedAttempts {
            let position = generator.hash2(Self.salt, attempt)
            candidates.append(Candidate(column: first + Int(position % UInt64(last - first + 1)),
                                        mirrored: (position >> 32) & 1 == 1))
        }
        for column in stride(from: first, through: last, by: Self.scanStep) {
            candidates.append(Candidate(column: column, mirrored: false))
            candidates.append(Candidate(column: column, mirrored: true))
        }
        return candidates.filter { blockedBefore[$0.column + BossArena.width] == blockedBefore[$0.column] }
    }

    private func arena(at candidate: Candidate) -> BossArena {
        BossArena(originX: candidate.column - width / 2, originY: originRow - height / 2,
                  mirrored: candidate.mirrored)
    }

    /// The body positions beside the door that fit its height: a body on one of
    /// them walks straight in.
    private func doorApproaches(of arena: BossArena) -> [Int] {
        (0...(BossArena.doorHeight - FixtureCharacter.height)).map {
            key(arena.bodyOrigin(column: -FixtureCharacter.width, row: BossArena.mainFloorRow + $0,
                                 bodyWidth: FixtureCharacter.width))
        }
    }

    /// Turns the protected materials that stop a body on its next step out of
    /// `bodies` into rock. A cell is refused for its own material, for a pool
    /// or sand above it, or for a dangerous neighbour, so its neighbours turn
    /// too. False when there is none.
    private func fillPools(around bodies: Reach, in grid: inout [[Material]], open: [Bool], carvable: [Bool],
                           keptOut: [Bool]) -> Bool {
        var filled = false
        for corner in bodies.order {
            let gx = corner % width
            let gy = corner / width
            for row in max(1, gy - 1)...min(height - 2, gy + FixtureCharacter.height) {
                for column in max(1, gx - 1)...min(width - 2, gx + FixtureCharacter.width) {
                    let cell = row * width + column
                    guard !open[cell], !carvable[cell], !keptOut[cell] else { continue }
                    for y in max(1, row - 1)...min(height - 2, row + 1) {
                        for x in max(1, column - 1)...min(width - 2, column + 1)
                        where !keptOut[y * width + x] && CaveWorldGenerator.protected.contains(grid[y][x]) {
                            grid[y][x] = .solid
                            filled = true
                        }
                    }
                }
            }
        }
        return filled
    }

    /// The arena and the grid with it stamped and connected, or nil when this
    /// position cannot be connected.
    private func stamp(_ candidate: Candidate, on grid: [[Material]], open baseOpen: [Bool], carvable baseCarvable: [Bool],
                       spawn: (Int, Int), goal: (Int, Int)) -> (BossArena, [[Material]])? {
        let arena = arena(at: candidate)
        let doorstep = (0..<BossArena.doorHeight).map {
            key(arena.bodyOrigin(column: -1, row: BossArena.mainFloorRow + $0, bodyWidth: 1))
        }
        // Loose material next to the door would run or fall into the arena.
        guard doorstep.allSatisfy({
            !generator.isProtected(grid, $0 % width, $0 / width, width: width, height: height)
        }) else { return nil }

        var open = baseOpen
        var carvable = baseCarvable
        var changes: [(key: Int, material: Material)] = []
        let rect = arena.outerRect
        for y in rect.minY...rect.maxY {
            for x in rect.minX...rect.maxX {
                let position = CellPosition(x: x, y: y)
                guard let material = arena.material(at: position) else { continue }
                changes.append((key(position), material))
                open[key(position)] = material == .empty
                carvable[key(position)] = false
            }
        }
        // Connectors also lead through open cells that must not be carved, such
        // as the spawn shaft: they change nothing there, and can leave it.
        let passable = zip(open, carvable).map { $0 || $1 }

        let bodyWidth = FixtureCharacter.width
        let bodyHeight = FixtureCharacter.height
        let spawnKey = spawn.1 * width + spawn.0
        let insideDoor = key(arena.bodyOrigin(column: BossArena.wallThickness, row: BossArena.mainFloorRow,
                                              bodyWidth: bodyWidth))
        let openBodies = boxes(in: open, width: bodyWidth, height: bodyHeight)
        let bodies = reach(from: spawnKey, through: openBodies)
        if !bodies.visited[insideDoor] {
            let targets = Set(doorApproaches(of: arena))
            guard let path = connector(from: bodies, through: boxes(in: passable, width: bodyWidth, height: bodyHeight),
                                       free: openBodies, to: targets.contains) else { return nil }
            for corner in path {
                for row in 0..<bodyHeight {
                    for cell in (corner + row * width)..<(corner + row * width + bodyWidth) where !open[cell] {
                        open[cell] = true
                        changes.append((cell, .empty))
                    }
                }
            }
        }

        let goalKey = goal.1 * width + goal.0
        let cells = reach(from: spawnKey, through: open)
        if !cells.visited[goalKey] {
            // Ends in any cell already connected to the goal.
            let goalCells = reach(from: goalKey, through: open).visited
            guard let path = connector(from: cells, through: passable,
                                       free: boxes(in: open, width: bodyWidth, height: bodyHeight),
                                       to: { goalCells[$0] }) else { return nil }
            for cell in path where !open[cell] {
                open[cell] = true
                changes.append((cell, .empty))
            }
        }

        var stamped = grid
        for change in changes { stamped[change.key / width][change.key % width] = change.material }
        // The exit band also lies outside the arena; its floor must not be dug out.
        for gx in 0..<width { stamped[0][gx] = .sanctuaryWall }
        generator.removeUnsupported(grid: &stamped, width: width, height: height)
        let finalBodies = boxes(in: openCells(stamped), width: bodyWidth, height: bodyHeight)
        guard reach(from: spawnKey, through: finalBodies).visited[insideDoor] else { return nil }
        return (arena, stamped)
    }

    private func key(_ position: CellPosition) -> Int {
        (position.y + height / 2) * width + position.x + width / 2
    }

    private func openCells(_ grid: [[Material]]) -> [Bool] {
        grid.flatMap { row in row.map { $0 == .empty } }
    }

    /// Cells a connector may carve: not the border, a kept-out cell, a
    /// cell the generator's repairs protect, or a neighbour of a dangerous one.
    private func carvableCells(_ grid: [[Material]], keptOut: [Bool]) -> [Bool] {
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
    private func boxes(in allowed: [Bool], width boxWidth: Int, height boxHeight: Int) -> [Bool] {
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
    private func reach(from start: Int, through passable: [Bool]) -> Reach {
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
    private func connector(from reached: Reach, through passable: [Bool], free: [Bool],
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

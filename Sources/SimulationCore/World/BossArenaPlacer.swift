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
    private let search: CaveBodyConnector
    private let width: Int
    private let height: Int
    /// Grid row of the arena's bottom edge: the exit well's feet row is the
    /// exit band row.
    private let originRow: Int

    init(generator: CaveWorldGenerator) {
        self.generator = generator
        search = CaveBodyConnector(generator: generator)
        width = generator.size.width
        height = generator.size.height
        originRow = height / CaveRun.completionBandFraction - BossArena.wallThickness
    }

    private struct Candidate {
        let column: Int
        let mirrored: Bool
    }

    /// Places the arena at the first candidate that keeps the level playable
    /// and touches no `excluded` cell, and no `avoiding` cell either unless only
    /// such a place is left (`retried`). When pools seal the spawn off from every
    /// candidate, those over `avoiding` cells included, they become rock first.
    /// Returns nil, with the grid unchanged, when the world is too small, when the
    /// `excluded` cells leave no candidate (nothing is filled then), or when no
    /// candidate works.
    func place(grid: inout [[Material]], spawn: (Int, Int), goal: (Int, Int),
               excluded: [Set<Int>], avoiding: Set<Int>) -> (arena: BossArena, retried: Bool)? {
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
        var ground = Ground(grid: grid, search: search, spawn: spawn, keptOut: keptOut)
        let everywhere = candidates(keptOut: keptOut)
        guard !everywhere.isEmpty else { return nil }
        while !everywhere.contains(where: { isConnectable($0, on: ground) }) {
            var filled = ground.grid
            guard fillPools(around: ground.bodies, in: &filled, open: ground.open, carvable: ground.carvable,
                            keptOut: keptOut) else { return nil }
            ground = Ground(grid: filled, search: search, spawn: spawn, keptOut: keptOut)
        }
        if !avoiding.isEmpty {
            var keptOutToo = keptOut
            for key in avoiding { keptOutToo[key] = true }
            let apart = Ground(grid: ground.grid, search: search, spawn: spawn, keptOut: keptOutToo)
            if let (arena, stamped) = firstStamp(of: candidates(keptOut: keptOutToo), on: apart, spawn: spawn, goal: goal) {
                grid = stamped
                return (arena, false)
            }
        }
        guard let (arena, stamped) = firstStamp(of: everywhere, on: ground, spawn: spawn, goal: goal) else { return nil }
        grid = stamped
        return (arena, !avoiding.isEmpty)
    }

    /// A grid to place in, with what the searches for one keep-out set read from it.
    private struct Ground {
        let grid: [[Material]]
        let open: [Bool]
        let carvable: [Bool]
        /// The body positions a connector from the spawn can lead to.
        let bodies: CaveBodyConnector.Reach

        init(grid: [[Material]], search: CaveBodyConnector, spawn: (Int, Int), keptOut: [Bool]) {
            self.grid = grid
            open = search.openCells(grid)
            carvable = search.carvableCells(grid, keptOut: keptOut)
            bodies = search.reach(from: spawn.1 * search.width + spawn.0,
                                  through: search.boxes(in: zip(open, carvable).map { $0 || $1 },
                                                        width: PlannedBody.width, height: PlannedBody.height))
        }
    }

    /// Stamping an arena opens no other way to its door, so a candidate that
    /// cannot be connected before it is stamped cannot be connected at all.
    private func isConnectable(_ candidate: Candidate, on ground: Ground) -> Bool {
        doorApproaches(of: arena(at: candidate)).contains { ground.bodies.visited[$0] }
    }

    private func firstStamp(of candidates: [Candidate], on ground: Ground,
                            spawn: (Int, Int), goal: (Int, Int)) -> (BossArena, [[Material]])? {
        for candidate in candidates where isConnectable(candidate, on: ground) {
            if let stamped = stamp(candidate, on: ground.grid, open: ground.open, carvable: ground.carvable,
                                   spawn: spawn, goal: goal) {
                return stamped
            }
        }
        return nil
    }

    /// False when a way open in `before` is closed in `after`: open cells from
    /// the spawn to the goal, or the playable or the planned body from the spawn to
    /// the goal or into the arena door.
    func keepsRoutes(before: [[Material]], after: [[Material]], spawn: (Int, Int), goal: (Int, Int),
                     arena: BossArena?) -> Bool {
        let had = routes(before, spawn: spawn, goal: goal, arena: arena)
        let has = routes(after, spawn: spawn, goal: goal, arena: arena)
        return zip(had, has).allSatisfy { !$0 || $1 }
    }

    /// Which of the `keepsRoutes` ways the grid has: the cells', then each body's
    /// to the goal and to the door.
    private func routes(_ grid: [[Material]], spawn: (Int, Int), goal: (Int, Int),
                        arena: BossArena?) -> [Bool] {
        let open = search.openCells(grid)
        let spawnKey = spawn.1 * width + spawn.0
        let cellRoute = search.reach(from: spawnKey, through: open).visited[goal.1 * width + goal.0]
        let bodies = [(FixtureCharacter.width, FixtureCharacter.height), (PlannedBody.width, PlannedBody.height)]
        return [cellRoute] + bodies.flatMap { bodyWidth, bodyHeight in
            bodyRoutes(open: open, spawnKey: spawnKey, goal: goal, arena: arena,
                       bodyWidth: bodyWidth, bodyHeight: bodyHeight)
        }
    }

    /// Whether a body of this size gets from the spawn to the goal, and into the door.
    private func bodyRoutes(open: [Bool], spawnKey: Int, goal: (Int, Int), arena: BossArena?,
                            bodyWidth: Int, bodyHeight: Int) -> [Bool] {
        // No body fits between the borders of a smaller grid.
        guard width >= bodyWidth + 2, height >= bodyHeight + 2 else { return [false, false] }
        let bodies = search.reach(from: spawnKey,
                                  through: search.boxes(in: open, width: bodyWidth, height: bodyHeight))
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
        return [bodyRoute, doorRoute]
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
        (0...(BossArena.doorHeight - PlannedBody.height)).map {
            key(arena.bodyOrigin(column: -PlannedBody.width, row: BossArena.mainFloorRow + $0,
                                 bodyWidth: PlannedBody.width))
        }
    }

    /// Turns the protected materials that stop a body on its next step out of
    /// `bodies` into rock. A cell is refused for its own material, for a pool
    /// or sand above it, or for a dangerous neighbour, so its neighbours turn
    /// too. False when there is none.
    private func fillPools(around bodies: CaveBodyConnector.Reach, in grid: inout [[Material]], open: [Bool], carvable: [Bool],
                           keptOut: [Bool]) -> Bool {
        var filled = false
        for corner in bodies.order {
            let gx = corner % width
            let gy = corner / width
            for row in max(1, gy - 1)...min(height - 2, gy + PlannedBody.height) {
                for column in max(1, gx - 1)...min(width - 2, gx + PlannedBody.width) {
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

        let bodyWidth = PlannedBody.width
        let bodyHeight = PlannedBody.height
        let spawnKey = spawn.1 * width + spawn.0
        let insideDoor = key(arena.bodyOrigin(column: BossArena.wallThickness, row: BossArena.mainFloorRow,
                                              bodyWidth: bodyWidth))
        let openBodies = search.boxes(in: open, width: bodyWidth, height: bodyHeight)
        let bodies = search.reach(from: spawnKey, through: openBodies)
        if !bodies.visited[insideDoor] {
            let targets = Set(doorApproaches(of: arena))
            let passableBodies = search.boxes(in: passable, width: bodyWidth, height: bodyHeight)
            guard let path = search.connector(from: bodies, through: passableBodies, free: openBodies,
                                              to: targets.contains) else { return nil }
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
        let cells = search.reach(from: spawnKey, through: open)
        if !cells.visited[goalKey] {
            // Ends in any cell already connected to the goal.
            let goalCells = search.reach(from: goalKey, through: open).visited
            guard let path = search.connector(from: cells, through: passable,
                                              free: search.boxes(in: open, width: bodyWidth, height: bodyHeight),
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
        let finalBodies = search.boxes(in: search.openCells(stamped), width: bodyWidth, height: bodyHeight)
        guard search.reach(from: spawnKey, through: finalBodies).visited[insideDoor] else { return nil }
        return (arena, stamped)
    }

    private func key(_ position: CellPosition) -> Int {
        (position.y + height / 2) * width + position.x + width / 2
    }
}

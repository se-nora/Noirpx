/// Independent witness search for a way from the spawn to the Cave Run exit band.
///
/// A found route is a list of inputs that drives the real `FixtureCharacter.advance` from the spawn
/// into the band without damage in the static world. The probe may miss a route: only a closed flood
/// (`.floodClosed`) is a proof that the static world has none.
///
/// Neither verdict carries over to a live run. The limits of the static world:
/// - No material ticks: liquid flow and settling are not covered.
/// - The frozen status of a wet body on ice and the falling ice of level 5 are not covered.
/// - Gold is solid here, while a live `CaveRun` collects gold within one cell of the body each tick.
///   This cuts both ways: gold can block the probe, and a found route can stand or jump on gold that
///   live play removes.
@testable import SimulationCore

// MARK: - World

/// What the per-tick rules say about the character after one `advance`.
enum ExitRouteTick: Equatable {
    /// The body left the world, touched lava, acid or fire, or landed from a damaging height.
    case discarded
    case reachedBand
    case landed
    case moving
}

/// A static world a character moves in: one snapshot, no material ticks.
/// Grid coordinates: (0, 0) is the bottom-left cell, y grows upward.
struct ExitRouteWorld {
    let width: Int
    let height: Int
    /// Bottom-left cell of the body at the start.
    let spawn: CellPosition
    /// A body whose bottom row is at or below this row has reached the exit.
    let bandRow: Int
    let startEnergy: Int
    let snapshot: SimulationSnapshot
    private let blockingSums: [Int32]
    private let hazardSums: [Int32]

    /// `grid[y][x]`, row 0 at the bottom.
    init(grid: [[Material]], spawn: CellPosition, bandRow: Int,
         startEnergy: Int = FixtureCharacter.maxLevitationEnergy) {
        let height = grid.count
        let width = grid.first?.count ?? 0
        self.width = width
        self.height = height
        self.spawn = spawn
        self.bandRow = bandRow
        self.startEnergy = startEnergy

        var chunkCells: [ChunkPosition: [Material]] = [:]
        var blockingSums = [Int32](repeating: 0, count: (width + 1) * (height + 1))
        var hazardSums = blockingSums
        for y in 0..<height {
            for x in 0..<width {
                let material = grid[y][x]
                let above = (y + 1) * (width + 1) + x
                let below = y * (width + 1) + x
                let hazard = material == .lava || material == .acid || material == .fire
                blockingSums[above + 1] = (material.blocksCharacter ? 1 : 0)
                    + blockingSums[below + 1] + blockingSums[above] - blockingSums[below]
                hazardSums[above + 1] = (hazard ? 1 : 0)
                    + hazardSums[below + 1] + hazardSums[above] - hazardSums[below]
                if material != .empty {
                    let (chunk, index) = SimulationGrid.locate(CellPosition(x: x, y: y))
                    chunkCells[chunk, default: Array(repeating: .empty, count: SimulationGrid.cellCount)][index] = material
                }
            }
        }
        self.blockingSums = blockingSums
        self.hazardSums = hazardSums
        snapshot = SimulationSnapshot(
            tick: 0, seed: 0, randomState: 0,
            chunks: chunkCells.map { ChunkSnapshot(position: $0.key, cells: $0.value) },
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: [])
    }

    /// The generated cells of `world`, with its bottom-left extent at grid (0, 0).
    init(world: CaveWorld) {
        let extents = world.extents
        var grid = Array(repeating: Array(repeating: Material.empty, count: extents.maxX - extents.minX + 1),
                         count: extents.maxY - extents.minY + 1)
        for (position, material) in world.cells {
            grid[position.y - extents.minY][position.x - extents.minX] = material
        }
        self.init(grid: grid,
                  spawn: CellPosition(x: world.spawn.x - extents.minX, y: world.spawn.y - extents.minY),
                  bandRow: world.size.height / CaveRun.completionBandFraction)
    }

    // MARK: Played worlds

    /// Run seed and world generation seed of `level` in a run started with seed `base`.
    static func playedSeeds(base: UInt64, level: Int) -> (run: UInt64, generation: UInt64) {
        var run = base
        for next in stride(from: 2, through: level, by: 1) {
            run = CaveRun.nextRunSeed(after: run, nextLevel: next)
        }
        return (run, CaveRun.generationSeed(runSeed: run, level: level))
    }

    /// The world a run of normal play, started with seed `base`, reaches at `level`.
    static func playedWorld(base: UInt64, level: Int, width: Int, height: Int) -> CaveWorld {
        CaveWorldGenerator(seed: playedSeeds(base: base, level: level).generation, width: width, height: height,
                           biomeConfig: CaveBiomeRoster.config(forLevel: level, height: height),
                           includesBossArena: CaveRun.requiresBossArena(level: level, width: width, height: height,
                                                                        modifiers: .none)).generate()
    }

    // MARK: Positions

    /// Whether the body at (x, y) is inside the world and overlaps no blocking cell.
    func fits(_ x: Int, _ y: Int) -> Bool {
        isInside(x, y) && bodyCount(blockingSums, x, y) == 0
    }

    private func isInside(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x <= width - FixtureCharacter.width && y <= height - FixtureCharacter.height
    }

    private func bodyCount(_ sums: [Int32], _ x: Int, _ y: Int) -> Int32 {
        let top = (y + FixtureCharacter.height) * (width + 1)
        let bottom = y * (width + 1)
        let right = x + FixtureCharacter.width
        return sums[top + right] - sums[bottom + right] - sums[top + x] + sums[bottom + x]
    }

    /// Unit steps from each body position (index `y * width + x`) to the nearest one in the band,
    /// -1 where the band cannot be reached. Ignores gravity and jump rules. Every move of
    /// `FixtureCharacter.advance` is a chain of unit steps through positions that fit, so a position
    /// with -1 has no route in the static world when `avoidingHazards` is false.
    func floodDistancesToBand(avoidingHazards: Bool) -> [Int32] {
        func isOpen(_ x: Int, _ y: Int) -> Bool {
            fits(x, y) && (!avoidingHazards || bodyCount(hazardSums, x, y) == 0)
        }
        var distances = [Int32](repeating: -1, count: width * height)
        var queue: [Int] = []
        for y in stride(from: 0, through: min(bandRow, height - 1), by: 1) {
            for x in 0..<width where isOpen(x, y) {
                distances[y * width + x] = 0
                queue.append(y * width + x)
            }
        }
        var head = 0
        while head < queue.count {
            let index = queue[head]
            head += 1
            let x = index % width
            let y = index / width
            for (nextX, nextY) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where isOpen(nextX, nextY) {
                let next = nextY * width + nextX
                if distances[next] < 0 {
                    distances[next] = distances[index] + 1
                    queue.append(next)
                }
            }
        }
        return distances
    }

    // MARK: Per-tick rules

    /// A fresh character at the spawn.
    func startCharacter() -> FixtureCharacter {
        var character = FixtureCharacter(position: spawn)
        character.levitationEnergy = startEnergy
        return character
    }

    /// The rules applied after every tick, in this order.
    func judge(_ character: FixtureCharacter) -> ExitRouteTick {
        let x = character.position.x
        let y = character.position.y
        guard isInside(x, y), bodyCount(hazardSums, x, y) == 0 else { return .discarded }
        if character.landedThisTick && character.lastLandingFallDistance > PlayerVitals.safeFallCells {
            return .discarded
        }
        if y <= bandRow { return .reachedBand }
        return character.landedThisTick ? .landed : .moving
    }

    /// One tick of `character` under `input`, then the rules.
    func step(_ character: inout FixtureCharacter, _ input: CharacterInput) throws -> ExitRouteTick {
        try character.advance(snapshot: snapshot, horizontal: input.horizontal,
                              jump: input.jump, heldJump: input.heldJump)
        return judge(character)
    }

    /// Whether `inputs`, played from a fresh character, reach the band before any tick is discarded.
    func replayReachesBand(_ inputs: [CharacterInput]) throws -> Bool {
        var character = startCharacter()
        for input in inputs {
            switch try step(&character, input) {
            case .discarded: return false
            case .reachedBand: return true
            case .landed, .moving: continue
            }
        }
        return false
    }
}

// MARK: - Search

enum ExitRouteVerdict: Equatable {
    enum Failure: Equatable {
        /// The body cannot get to the band by any movement in the static world: a proof there only.
        case floodClosed
        /// The search ran out of states: not found, not a proof.
        case searchExhausted
        /// The search hit its expansion cap: not found, not a proof.
        case capReached
    }

    /// Inputs, one per tick from a fresh character at the spawn, that reach the band.
    case route([CharacterInput])
    case noRoute(Failure)
}

struct ExitRouteReport: Equatable {
    let verdict: ExitRouteVerdict
    let expansions: Int
    /// Whether the body can be moved to the band ignoring gravity and hazards (upper bound).
    let floodReachesBand: Bool
    /// The same, also keeping the body out of lava, acid and fire. Diagnostic only.
    let hazardFreeFloodReachesBand: Bool
}

struct ExitRouteProbeError: Error {
    /// A witness found by the search did not reach the band when replayed.
    let witness: [CharacterInput]
}

/// Best-first search over real `FixtureCharacter` values, nearest to the band first.
struct ExitRouteProbe {
    /// Whether the search may press jump.
    var jumps = true
    /// Whether the search may hold jump to levitate.
    var levitates = true
    /// Expansion cap of the coarse pass (4-tick airborne moves).
    var coarseCap = 40_000
    /// Expansion cap of the fine pass (1-tick airborne moves), run when the coarse pass finds nothing.
    var fineCap = 160_000

    func probe(_ world: ExitRouteWorld) throws -> ExitRouteReport {
        // The flood proves nothing for a body that starts inside rock, so no claim is made for it.
        guard world.fits(world.spawn.x, world.spawn.y) else {
            return ExitRouteReport(verdict: .noRoute(.searchExhausted), expansions: 0, floodReachesBand: false,
                                   hazardFreeFloodReachesBand: false)
        }
        let distances = world.floodDistancesToBand(avoidingHazards: false)
        let spawnIndex = world.spawn.y * world.width + world.spawn.x
        let floodReachesBand = distances[spawnIndex] >= 0
        let hazardFree = floodReachesBand
            && world.floodDistancesToBand(avoidingHazards: true)[spawnIndex] >= 0
        func report(_ verdict: ExitRouteVerdict, _ expansions: Int) -> ExitRouteReport {
            ExitRouteReport(verdict: verdict, expansions: expansions, floodReachesBand: floodReachesBand,
                            hazardFreeFloodReachesBand: hazardFree)
        }
        guard floodReachesBand else { return report(.noRoute(.floodClosed), 0) }

        var search = ExitRouteSearch(world: world, distances: distances, probe: self,
                                     airTicks: 4, velocityBucket: 2)
        var verdict = try search.run(cap: coarseCap)
        var expansions = search.expansions
        if case .noRoute = verdict {
            search = ExitRouteSearch(world: world, distances: distances, probe: self,
                                     airTicks: 1, velocityBucket: 1)
            verdict = try search.run(cap: fineCap)
            expansions += search.expansions
        }
        return report(verdict, expansions)
    }
}

/// One pass of the search.
private struct ExitRouteSearch {
    /// `first` on the first tick, then `held` for the rest of `ticks`.
    struct Move {
        let first: CharacterInput
        let held: CharacterInput
        let ticks: Int
        var isJump: Bool { first.jump }
    }

    struct Node {
        let character: FixtureCharacter
        /// -1 for the start.
        let parent: Int
        let move: Move?
        let moveTicks: Int
        let restTicks: Int
    }

    struct Key: Hashable {
        let x: Int
        let y: Int
        let grounded: Bool
        let velocity: Int
    }

    /// The two things that make one state at a `Key` better than another.
    struct Resources {
        let energy: Int
        let fall: Int

        func covers(_ other: Resources) -> Bool { energy >= other.energy && fall <= other.fall }
    }

    static let statesPerKey = 4

    let world: ExitRouteWorld
    let distances: [Int32]
    let velocityBucket: Int
    let groundedMoves: [Move]
    let airborneMoves: [Move]
    private(set) var expansions = 0
    private var nodes: [Node] = []
    private var kept: [Key: [Resources]] = [:]
    /// Binary min-heap of `distance << 32 | node index`.
    private var queue: [UInt64] = []

    init(world: ExitRouteWorld, distances: [Int32], probe: ExitRouteProbe, airTicks: Int, velocityBucket: Int) {
        self.world = world
        self.distances = distances
        self.velocityBucket = velocityBucket
        let holds = probe.levitates ? [false, true] : [false]
        var grounded: [Move] = []
        for direction in [-1, 1] {
            let walk = CharacterInput(horizontal: direction)
            grounded += [1, 4].map { Move(first: walk, held: walk, ticks: $0) }
        }
        var airborne: [Move] = []
        for direction in [-1, 0, 1] {
            for held in holds {
                let input = CharacterInput(horizontal: direction, heldJump: held)
                airborne.append(Move(first: input, held: input, ticks: airTicks))
                if probe.jumps {
                    let press = CharacterInput(horizontal: direction, jump: true, heldJump: held)
                    grounded.append(Move(first: press, held: input, ticks: airTicks))
                }
            }
        }
        groundedMoves = grounded
        airborneMoves = airborne
    }

    mutating func run(cap: Int) throws -> ExitRouteVerdict {
        add(Node(character: world.startCharacter(), parent: -1, move: nil, moveTicks: 0, restTicks: 0))
        while let index = pop() {
            if expansions == cap { return .noRoute(.capReached) }
            expansions += 1
            let character = nodes[index].character
            for move in character.grounded ? groundedMoves : airborneMoves {
                if let witness = try apply(move, to: character, parent: index) {
                    guard try world.replayReachesBand(witness) else { throw ExitRouteProbeError(witness: witness) }
                    return .route(witness)
                }
            }
        }
        return .noRoute(.searchExhausted)
    }

    /// Plays `move` and any rest after a landing; returns the witness when the band is reached.
    private mutating func apply(_ move: Move, to start: FixtureCharacter, parent: Int) throws -> [CharacterInput]? {
        var character = start
        var outcome = ExitRouteTick.moving
        var moveTicks = 0
        while moveTicks < move.ticks && outcome == .moving {
            outcome = try world.step(&character, moveTicks == 0 ? move.first : move.held)
            moveTicks += 1
            // A press that does not leave the ground rising is not a jump.
            if move.isJump && moveTicks == 1 && (character.grounded || character.verticalVelocity <= 0) {
                return nil
            }
        }
        var restTicks = 0
        if outcome == .landed {
            while (outcome == .landed || outcome == .moving) && character.grounded
                    && character.levitationEnergy < character.effectiveMaxLevitationEnergy {
                outcome = try world.step(&character, CharacterInput())
                restTicks += 1
            }
        }
        let node = Node(character: character, parent: parent, move: move, moveTicks: moveTicks, restTicks: restTicks)
        switch outcome {
        case .discarded: return nil
        case .reachedBand: return inputs(endingAt: node)
        case .landed, .moving:
            add(node)
            return nil
        }
    }

    private func inputs(endingAt last: Node) -> [CharacterInput] {
        var chain = [last]
        while chain[chain.count - 1].parent >= 0 {
            chain.append(nodes[chain[chain.count - 1].parent])
        }
        var inputs: [CharacterInput] = []
        for node in chain.reversed() {
            guard let move = node.move else { continue }
            inputs.append(move.first)
            inputs += Array(repeating: move.held, count: node.moveTicks - 1)
            inputs += Array(repeating: CharacterInput(), count: node.restTicks)
        }
        return inputs
    }

    /// Queues `node` unless a kept state at the same key is at least as good.
    private mutating func add(_ node: Node) {
        let character = node.character
        let position = character.position
        let velocity = character.verticalVelocity
        let key = Key(x: position.x, y: position.y, grounded: character.grounded,
                      velocity: velocity >= 0 ? velocity / velocityBucket
                                              : (velocity - velocityBucket + 1) / velocityBucket)
        let resources = Resources(energy: character.levitationEnergy,
                                  fall: character.fallStartY.map { $0 - position.y } ?? 0)
        var states = kept[key] ?? []
        if states.contains(where: { $0.covers(resources) }) { return }
        states.removeAll { resources.covers($0) }
        if states.count == Self.statesPerKey { return }
        states.append(resources)
        kept[key] = states
        push(UInt64(distances[position.y * world.width + position.x]) << 32 | UInt64(nodes.count))
        nodes.append(node)
    }

    private mutating func push(_ entry: UInt64) {
        queue.append(entry)
        var child = queue.count - 1
        while child > 0 && queue[child] < queue[(child - 1) / 2] {
            queue.swapAt(child, (child - 1) / 2)
            child = (child - 1) / 2
        }
    }

    private mutating func pop() -> Int? {
        guard let top = queue.first else { return nil }
        let last = queue.removeLast()
        if !queue.isEmpty {
            queue[0] = last
            var parent = 0
            while true {
                var least = parent
                for child in [2 * parent + 1, 2 * parent + 2]
                where child < queue.count && queue[child] < queue[least] {
                    least = child
                }
                if least == parent { break }
                queue.swapAt(parent, least)
                parent = least
            }
        }
        return Int(top & 0xffff_ffff)
    }
}

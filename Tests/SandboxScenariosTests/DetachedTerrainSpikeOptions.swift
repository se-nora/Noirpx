import Dispatch
@testable import SimulationCore

/// What terrain does once it is cut free.
enum SpikeOption: String, CaseIterable {
    /// Today's behaviour and the timing baseline: nothing is searched.
    case staysFloating
    /// Every cell turns to sand.
    case crumbles
    /// Wood turns to coal, which still burns; everything else turns to sand.
    case crumblesWoodToCoal
    /// Falls without rotating and is stamped back where it lands.
    case fallsWhole
}

/// A piece lifted out of the grid. Its cells keep their materials, heat and
/// burning unchanged until it lands.
struct SpikeFallingPiece: Hashable {
    let id: Int
    /// Rows moved since the piece came free; never positive.
    var offsetY = 0
    /// At the positions they came free from, sorted by (y, x).
    let cells: [SpikePieceCell]
    var velocityQ8: Int32 = 0
    var remainderQ8: Int32 = 0
    /// The original positions right below the cells with no piece cell under them.
    let leadingPositions: [CellPosition]

    init(id: Int, cells: [SpikePieceCell]) {
        precondition(!cells.isEmpty, "A piece has at least one cell")
        self.id = id
        self.cells = cells
        let positions = Set(cells.map(\.position))
        leadingPositions = cells.map { CellPosition(x: $0.position.x, y: $0.position.y - 1) }
            .filter { !positions.contains($0) }
    }

    /// Where the piece has carried `original`.
    func current(_ original: CellPosition) -> CellPosition {
        CellPosition(x: original.x, y: original.y + offsetY)
    }

    var lowestY: Int { cells[0].position.y + offsetY }
}

/// Where the cells of every detached piece went, summed over all steps.
struct SpikeAccounting: Equatable {
    var detached = 0
    var converted = 0
    /// Ice and permafrost of a crumbled piece, which settle by themselves.
    var alreadyLoose = 0
    var inFlight = 0
    var stamped = 0
    /// Cells of a landed piece whose place was taken or not writable: lost.
    var unstampable = 0
    /// Liquid and powder moved out of a landing piece's way.
    var relocatedLoose = 0
    var overwrittenGas = 0
    /// Liquid and powder in a landing piece's way that found no free cell.
    var lostLoose = 0
    /// Cells of pieces made only of ice and permafrost. They fall by themselves
    /// and are found again on every tick they move, so they are not `detached`.
    var skippedSettling = 0
}

/// Nanoseconds each phase of a step took; 0 for a phase the step did not run.
struct SpikePhaseTimes {
    var advance: UInt64 = 0
    var firstSnapshot: UInt64 = 0
    var collect: UInt64 = 0
    var search: UInt64 = 0
    var option: UInt64 = 0
    var secondSnapshot: UInt64 = 0
}

struct SpikeStepReport {
    var tick: UInt64
    /// Static cells the tick removed.
    var removed = 0
    /// nil under `staysFloating`, which searches nothing.
    var search: SpikeSearchResult?
    var phaseNanoseconds = SpikePhaseTimes()
}

enum SpikeError: Error, Equatable {
    /// The option phase changed `material`'s cell count by something else than it intended.
    case gridMismatch(material: Material, expected: Int, actual: Int)
    case staticCellMismatch(expected: Int, actual: Int)
    /// Detached cells are missing from the accounting or counted twice.
    case unaccountedCells(SpikeAccounting)
}

/// What happens to a scene from outside, by tick. The same script runs under every option.
struct SpikeScript {
    private(set) var commands: [UInt64: [SimulationCommand]]
    let explosions: [UInt64: [ExplosionInput]]

    init(commands: [SimulationCommand] = [], explosions: [UInt64: [ExplosionInput]] = [:]) {
        self.commands = Dictionary(grouping: commands, by: \.tick)
        self.explosions = explosions
        precondition(self.commands.allSatisfy { $0.key <= 1 || $0.value.count <= Simulation.maxSpellCommandsPerTick },
                     "The tick would drop the commands over its budget")
    }
}

/// Cells per material over a whole snapshot.
struct SpikeGridCount: Equatable {
    /// Indexed by raw value. `.empty` depends on which chunks are allocated and is never compared.
    private var cells = [Int](repeating: 0, count: Int(UInt8.max) + 1)

    init(_ snapshot: SimulationSnapshot) {
        for chunk in snapshot.fullChunks {
            for material in chunk.cells { cells[Int(material.rawValue)] += 1 }
        }
    }

    subscript(_ material: Material) -> Int { cells[Int(material.rawValue)] }

    var staticCells: Int {
        Material.allCases.reduce(0) { $0 + (SpikeSearch.isStatic($1) ? self[$1] : 0) }
    }
}

/// The changes one option phase intends to make to the grid, to hold against a full count.
struct SpikeGridChanges {
    private var differences = [Int](repeating: 0, count: Int(UInt8.max) + 1)

    mutating func replace(_ old: Material, with new: Material) {
        differences[Int(old.rawValue)] -= 1
        differences[Int(new.rawValue)] += 1
    }

    func check(before: SpikeGridCount, after: SpikeGridCount, staticDifference: Int) throws {
        for material in Material.allCases where material != .empty {
            let expected = before[material] + differences[Int(material.rawValue)]
            guard after[material] == expected else {
                throw SpikeError.gridMismatch(material: material, expected: expected, actual: after[material])
            }
        }
        let expected = before.staticCells + staticDifference
        guard after.staticCells == expected else {
            throw SpikeError.staticCellMismatch(expected: expected, actual: after.staticCells)
        }
    }
}

enum SpikeLanding {
    /// Cells above a displaced liquid or powder cell searched for a free one.
    static let relocationHeight = 64

    /// Writes `piece` back into the grid in (y, x) order. `others` are the
    /// pieces still in flight: nothing is moved into the cells they cover.
    /// Cells outside `area` are not writable.
    static func land(_ piece: SpikeFallingPiece, others: [SpikeFallingPiece], in simulation: inout Simulation,
                     area: SpikeSearchArea, accounting: inout SpikeAccounting, changes: inout SpikeGridChanges) {
        /// Built only when something has to move out of the way.
        var covered: Set<CellPosition>?
        func freeCell(above position: CellPosition, in simulation: Simulation) -> CellPosition? {
            let footprints = covered ?? Set((others + [piece]).flatMap { flying in
                flying.cells.map { flying.current($0.position) }
            })
            covered = footprints
            return (1...relocationHeight).lazy
                .map { CellPosition(x: position.x, y: position.y + $0) }
                .first { cell in
                    isWritable(cell, in: area) && simulation.material(at: cell) == .empty && !footprints.contains(cell)
                }
        }

        for cell in piece.cells {
            let target = piece.current(cell.position)
            let occupant = simulation.material(at: target)
            guard isWritable(target, in: area), !SpikeSearch.isStatic(occupant) else {
                accounting.unstampable += 1
                continue
            }
            let occupantThermal = simulation.thermalUnchecked(at: target)
            simulation.set(cell.material, at: target, thermal: cell.thermal)
            guard simulation.material(at: target) == cell.material else {
                accounting.unstampable += 1
                continue
            }
            accounting.stamped += 1
            changes.replace(occupant, with: cell.material)
            switch occupant.properties.phase {
            case .empty, .static:
                break
            case .gas, .energy:
                accounting.overwrittenGas += 1
            case .liquid, .powder:
                if let free = freeCell(above: target, in: simulation) {
                    simulation.set(occupant, at: free, thermal: occupantThermal)
                    changes.replace(.empty, with: occupant)
                    accounting.relocatedLoose += 1
                } else {
                    accounting.lostLoose += 1
                }
            }
        }
    }

    static func isWritable(_ position: CellPosition, in area: SpikeSearchArea) -> Bool {
        area.contains(SimulationGrid.locate(position).0)
    }
}

/// Runs one option from outside the simulation: every step advances one tick,
/// then finds and handles the terrain that tick cut free.
struct SpikeSession {
    /// Downward speed gained per tick, as `MaterialVelocityResolver` adds it.
    private static let accelerationQ8: Int32 = 128

    let option: SpikeOption
    private(set) var simulation: Simulation
    /// In flight, ordered by id.
    private(set) var pieces: [SpikeFallingPiece] = []
    private(set) var accounting = SpikeAccounting()
    private(set) var leftoverSeeds: [CellPosition] = []
    private(set) var maximumLeftovers = 0

    private let limits: SpikeSearchLimits
    private let script: SpikeScript
    private let activeChunks: ChunkRegion?
    private let checksGrid: Bool
    private var nextPieceID = 0
    /// The grid as the last step left it, the option's writes included, so they
    /// never count as removals. nil only between an option's first write and the
    /// snapshot that ends the step.
    private var baseline: SimulationSnapshot?

    /// - Parameter checksGrid: Counts every cell before and after each option
    ///   phase and throws on a difference it did not intend. Off when timing.
    init(simulation: Simulation, option: SpikeOption, limits: SpikeSearchLimits, script: SpikeScript,
         activeChunks: ChunkRegion? = nil, checksGrid: Bool = false) {
        self.simulation = simulation
        self.option = option
        self.limits = limits
        self.script = script
        self.activeChunks = activeChunks
        self.checksGrid = checksGrid
        baseline = simulation.snapshot
    }

    /// FNV-1a over what the simulation digest does not hold: the pieces in
    /// flight and the leftover seeds.
    var pieceStateHash: UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        func append(_ value: Int) { hash = fnv1aAppendWord(hash, UInt64(bitPattern: Int64(value))) }
        func append(_ position: CellPosition) {
            append(position.x)
            append(position.y)
        }
        append(pieces.count)
        for piece in pieces {
            append(piece.id)
            append(piece.offsetY)
            append(Int(piece.velocityQ8))
            append(Int(piece.remainderQ8))
            append(piece.cells.count)
            for cell in piece.cells {
                append(cell.position)
                append(Int(cell.material.rawValue))
                append(Int(cell.thermal.temperature))
                append(Int(cell.thermal.latentHeat))
                append(Int(cell.thermal.turnCount))
                append(cell.thermal.isBurning ? 1 : 0)
                append(Int(cell.thermal.burnElapsed))
                append(Int(cell.thermal.fireElapsed))
                append(Int(cell.thermal.steamDragPhase))
            }
        }
        append(leftoverSeeds.count)
        for seed in leftoverSeeds { append(seed) }
        return hash
    }

    mutating func step() throws -> SpikeStepReport {
        let tick = simulation.currentTick + 1
        var report = SpikeStepReport(tick: tick)
        for command in script.commands[tick] ?? [] { try simulation.enqueue(command) }
        simulation.pendingExplosions.append(contentsOf: script.explosions[tick] ?? [])

        var stopwatch = Stopwatch()
        try simulation.advance(activeChunks: activeChunks)
        report.phaseNanoseconds.advance = stopwatch.lap()

        guard option != .staysFloating else {
            baseline = simulation.snapshot
            report.phaseNanoseconds.firstSnapshot = stopwatch.lap()
            return report
        }

        var current: SimulationSnapshot? = simulation.snapshot
        report.phaseNanoseconds.firstSnapshot = stopwatch.lap()

        guard let previous = baseline.take(), let collected = current.take() else {
            preconditionFailure("Every step ends with a baseline")
        }
        let removed = SpikeSearch.removedStaticCells(previous: previous, current: collected)
        let seeds = SpikeSearch.seeds(removed: removed, in: collected)
        baseline = consume collected
        _ = consume previous
        report.removed = removed.count
        report.phaseNanoseconds.collect = stopwatch.lap()

        let result = search(seeds: seeds)
        leftoverSeeds = result.leftoverSeeds
        maximumLeftovers = max(maximumLeftovers, leftoverSeeds.count)
        report.search = result
        report.phaseNanoseconds.search = stopwatch.lap()

        let countBefore = checksGrid ? SpikeGridCount(simulation.snapshot) : nil
        let accountingBefore = accounting
        var changes = SpikeGridChanges()
        stopwatch = Stopwatch()
        for piece in result.detached { release(piece, changes: &changes) }
        movePieces(changes: &changes)
        report.phaseNanoseconds.option = stopwatch.lap()

        if baseline == nil {
            baseline = simulation.snapshot
            report.phaseNanoseconds.secondSnapshot = stopwatch.lap()
        }

        accounting.inFlight = pieces.reduce(0) { $0 + $1.cells.count }
        try checkAccounting()
        if let countBefore {
            let lifted = option == .fallsWhole ? accounting.detached - accountingBefore.detached : 0
            try changes.check(before: countBefore, after: SpikeGridCount(simulation.snapshot),
                              staticDifference: accounting.stamped - accountingBefore.stamped
                                - (accounting.converted - accountingBefore.converted) - lifted)
        }
        return report
    }

    private var area: SpikeSearchArea {
        SpikeSearchArea(worldRect: simulation.worldRect, active: activeChunks,
                        resident: simulation.isResidencyGated ? simulation.residentChunks : nil)
    }

    private func search(seeds: [CellPosition]) -> SpikeSearchResult {
        guard let baseline else { preconditionFailure("The search reads the snapshot the step just took") }
        return SpikeSearch.run(seeds: seeds, leftovers: leftoverSeeds, snapshot: baseline, area: area, limits: limits)
    }

    private func checkAccounting() throws {
        let accounted = switch option {
        case .staysFloating: 0
        case .crumbles, .crumblesWoodToCoal: accounting.converted + accounting.alreadyLoose
        case .fallsWhole: accounting.inFlight + accounting.stamped + accounting.unstampable
        }
        guard accounting.detached == accounted else { throw SpikeError.unaccountedCells(accounting) }
    }

    // MARK: - Releasing

    private mutating func release(_ piece: SpikeDetachedPiece, changes: inout SpikeGridChanges) {
        guard !piece.cells.allSatisfy({ SpikeSearch.isSettling($0.material) }) else {
            accounting.skippedSettling += piece.cells.count
            return
        }
        accounting.detached += piece.cells.count
        baseline = nil
        switch option {
        case .staysFloating:
            preconditionFailure("staysFloating searches nothing")
        case .crumbles:
            crumble(piece, woodTo: .sand, changes: &changes)
        case .crumblesWoodToCoal:
            crumble(piece, woodTo: .coal, changes: &changes)
        case .fallsWhole:
            for cell in piece.cells {
                simulation.set(.empty, at: cell.position)
                changes.replace(cell.material, with: .empty)
            }
            pieces.append(SpikeFallingPiece(id: nextPieceID, cells: piece.cells))
            nextPieceID += 1
        }
    }

    /// Coal keeps the wood's heat and burning; sand starts cold, as rock
    /// crumbled by a blast does.
    private mutating func crumble(_ piece: SpikeDetachedPiece, woodTo woodPowder: Material,
                                  changes: inout SpikeGridChanges) {
        for cell in piece.cells {
            guard !SpikeSearch.isSettling(cell.material) else {
                accounting.alreadyLoose += 1
                continue
            }
            let powder = cell.material == .wood ? woodPowder : .sand
            simulation.set(powder, at: cell.position, thermal: powder == .coal ? cell.thermal : .zero)
            changes.replace(cell.material, with: powder)
            accounting.converted += 1
        }
    }

    // MARK: - Falling

    /// Lets every piece fall for one tick at the speed of falling sand, one
    /// cell at a time.
    private mutating func movePieces(changes: inout SpikeGridChanges) {
        guard !pieces.isEmpty else { return }
        guard let motion = Material.sand.properties.motion else { preconditionFailure("Sand falls") }
        /// Cells to fall this tick by piece id.
        var steps: [Int: Int] = [:]
        for index in pieces.indices {
            let velocity = motion.limitedToTerminal(pieces[index].velocityQ8 - Self.accelerationQ8)
            let distance = velocity + pieces[index].remainderQ8
            pieces[index].velocityQ8 = velocity
            pieces[index].remainderQ8 = distance % 256
            steps[pieces[index].id] = min(Int(-distance / 256), motion.maximumStepsPerTick)
        }
        for subStep in 0..<motion.maximumStepsPerTick {
            guard subStep == 0 || steps.values.contains(where: { $0 > subStep }) else { return }
            landBlockedPieces(changes: &changes)
            moveOneCell(pieces.map { steps[$0.id, default: 0] > subStep })
        }
    }

    /// Lands every piece the world stops, until no landed piece stops another.
    private mutating func landBlockedPieces(changes: inout SpikeGridChanges) {
        let area = area
        var hasLanded = true
        while hasLanded {
            hasLanded = false
            for id in fallingOrder().map({ pieces[$0].id }) {
                guard let index = pieces.firstIndex(where: { $0.id == id }),
                      isStoppedByWorld(pieces[index], area: area) else { continue }
                let piece = pieces.remove(at: index)
                baseline = nil
                SpikeLanding.land(piece, others: pieces, in: &simulation, area: area,
                                  accounting: &accounting, changes: &changes)
                hasLanded = true
            }
        }
    }

    private func isStoppedByWorld(_ piece: SpikeFallingPiece, area: SpikeSearchArea) -> Bool {
        piece.leadingPositions.contains { original in
            let position = piece.current(original)
            guard SpikeLanding.isWritable(position, in: area) else { return true }
            switch simulation.material(at: position).properties.phase {
            case .static, .powder: return true
            case .empty, .liquid, .gas, .energy: return false
            }
        }
    }

    /// Moves the pieces marked in `isMoving` down together. One that would
    /// enter a resting piece rests as well and takes over its velocity, so
    /// interlocked pieces cannot hold each other up.
    private mutating func moveOneCell(_ wantsToMove: [Bool]) {
        guard wantsToMove.contains(true) else { return }
        var isMoving = wantsToMove
        /// Index of the resting piece that covers a cell.
        var resting: [CellPosition: Int] = [:]
        func rest(_ index: Int) {
            for cell in pieces[index].cells {
                let position = pieces[index].current(cell.position)
                if resting[position] == nil { resting[position] = index }
            }
        }
        for index in pieces.indices where !isMoving[index] { rest(index) }
        let order = fallingOrder()
        var hasStopped = !resting.isEmpty
        while hasStopped {
            hasStopped = false
            for index in order where isMoving[index] {
                let piece = pieces[index]
                guard let blocker = piece.leadingPositions.lazy.compactMap({ resting[piece.current($0)] }).first
                else { continue }
                isMoving[index] = false
                pieces[index].velocityQ8 = pieces[blocker].velocityQ8
                rest(index)
                hasStopped = true
            }
        }
        for index in pieces.indices where isMoving[index] { pieces[index].offsetY -= 1 }
    }

    /// Indices of `pieces`, lowest first, then by id.
    private func fallingOrder() -> [Int] {
        pieces.indices.sorted { (pieces[$0].lowestY, pieces[$0].id) < (pieces[$1].lowestY, pieces[$1].id) }
    }
}

private struct Stopwatch {
    private var start = DispatchTime.now().uptimeNanoseconds

    /// Nanoseconds since the last lap, or since the start.
    mutating func lap() -> UInt64 {
        let now = DispatchTime.now().uptimeNanoseconds
        defer { start = now }
        return now - start
    }
}

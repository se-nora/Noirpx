/// A finite 16,384 × 32,768-cell world streamed through a bounded resident
/// window around a focus cell.
///
/// The terrain comes from `StreamedWorldGenerator`, a pure function of the
/// seed and the cell. A residency-gated `Simulation` holds only resident
/// chunks: chunks near the focus are installed first (at most
/// `installBudgetPerTick` per tick, nearest first), the 9 × 9 chunks around
/// the focus are simulated, chunks up to `keepRadius` stay resident but
/// frozen, and chunks beyond it are evicted. An evicted chunk that an external
/// write touched moves to the `store` and returns from it; any other evicted
/// chunk regenerates.
///
/// Priority steps (the overloads taking `visible` and `priorities`) instead
/// install the camera's `.critical`, then `.high`, chunks within
/// `priorityLoadGap` of the visible range (at most
/// `maxPriorityInstallsPerTick` per tick) and evict chunks farther than
/// `priorityKeepGap` from it.
///
/// The material pass always runs the phased schedule
/// (`SimulationSchedule.phased(workers:)`) on `workerCount` workers, 1...64,
/// default 1. Results do not depend on the worker count.
///
/// A run is reproducible for a given seed, install budget and sequence of
/// calls, whatever the worker count. It is not invariant across install
/// budgets or recenter timing: what is resident decides what is simulated.
public struct StreamedWorld {
    // MARK: Geometry and residency constants

    /// Every cell of the world: x 0...16,383, y -32,768...-1 (y up, so the
    /// top row is y = -1 and depth = -1 - y).
    public static let worldCells = CellRect(minX: 0, minY: -32_768, maxX: 16_383, maxY: -1)
    /// Every simulation chunk of the world: 256 × 512 = 131,072 chunks.
    public static let worldChunks = ChunkRegion(x: 0...255, y: -512 ... -1)
    /// Side of a generation chunk in cells (8 × 8 simulation chunks).
    public static let generationChunkWidth = 512
    /// Declared maximum focus (camera) speed, in cells per axis per tick.
    public static let maxFocusStepPerTick = 8
    /// Declared maximum chunk installs per tick.
    public static let maxInstallsPerTick = 4
    /// Chebyshev radii, in chunks, around the focus chunk.
    public static let visibleRadius = 4
    public static let simulatedRadius = 4
    public static let wantedRadius = 6
    public static let keepRadius = 8
    /// Residency ceilings.
    public static let maxResidentGenerationChunks = 16
    public static let maxResidentSimulationChunks = 1_024
    public static let maxResidentCells = 4_194_304
    /// Acting-cell budget of the simulated region: at the measured upper
    /// bound of 14.1 µs per acting cell (Cave scenes on the scan schedule,
    /// p95 tick over acting cells), floor(5,000 / 14.1) = 355 acting cells fit the 5,000 µs
    /// material-pass share of the 8 ms tick budget, rounded down to a
    /// multiple of 256. The generator's pocket density keeps every sampled
    /// region under 3/4 of it.
    public static let maxActingCellsInSimulatedRegion = 256
    /// Largest Chebyshev gap, in chunks, from the visible range at which a
    /// .critical or .high chunk is installed (ViewportTracker's high band).
    public static let priorityLoadGap = 4
    /// Resident chunks whose gap to the visible range exceeds this are evicted.
    public static let priorityKeepGap = 5
    /// Install cap of priority-driven steps (visibility inequality, §6).
    public static let maxPriorityInstallsPerTick = 8

    /// Residency and load figures of the current state.
    public struct Stats: Equatable, Sendable {
        /// Distinct 512 × 512 generation chunks touched by resident chunks.
        public let residentGenerationChunks: Int
        public let residentSimulationChunks: Int
        /// Resident chunks holding at least one non-empty cell.
        public let allocatedSimulationChunks: Int
        /// Resident simulation chunks × 4,096.
        public let residentCells: Int
        public let storedModifiedChunks: Int
        /// Wanted chunks (within `wantedRadius`) not resident yet. The focus
        /// window's backlog; not a drain signal for priority steps.
        public let installBacklog: Int
        /// Acting cells of the chunks in `simulatedRegion`.
        public let actingCellsInSimulatedRegion: Int
    }

    /// What one streaming step changed.
    public struct StepReport: Equatable, Sendable {
        /// Installed chunks in install order: (distance, y, x) for focus
        /// steps; (priority, gap, y, x) for priority steps.
        public let installed: [ChunkPosition]
        /// The installed chunks that came from the store.
        public let installedFromStore: [ChunkPosition]
        /// Evicted chunks in (y, x) order.
        public let evicted: [ChunkPosition]
        /// The evicted chunks moved to the store.
        public let stored: [ChunkPosition]
        public let stats: Stats
    }

    /// Residency ceilings a plan must respect; the shipped values are the
    /// public constants, and tests lower them to reach `ceilingExceeded`.
    struct Ceilings: Equatable {
        var generationChunks: Int
        var simulationChunks: Int
        var cells: Int

        static let shipped = Ceilings(generationChunks: StreamedWorld.maxResidentGenerationChunks,
                                      simulationChunks: StreamedWorld.maxResidentSimulationChunks,
                                      cells: StreamedWorld.maxResidentCells)
    }

    /// The validated changes of one streaming step.
    private struct Plan {
        let focus: CellPosition
        let evictions: [ChunkPosition]
        let installs: [ChunkPosition]
    }

    public let generator: StreamedWorldGenerator
    public let installBudgetPerTick: Int
    let ceilings: Ceilings
    internal private(set) var simulation: Simulation
    public private(set) var store = ModifiedChunkStore()
    /// The focus cell of the last step; nil until the first `recenter` or `stream`.
    public private(set) var focus: CellPosition?

    /// An empty world: nothing resident, nothing allocated. Its material pass
    /// runs the phased schedule on `workers` workers.
    /// - Throws: `StreamedWorldError.invalidInstallBudget` unless
    ///   `1...maxInstallsPerTick` contains `installBudgetPerTick`, then
    ///   `SimulationError.invalidWorkerCount` unless
    ///   `1...SimulationSchedule.maximumWorkerCount` contains `workers`.
    public init(seed: UInt64, installBudgetPerTick: Int = maxInstallsPerTick, workers: Int = 1) throws {
        try self.init(seed: seed, installBudgetPerTick: installBudgetPerTick, ceilings: .shipped, workers: workers)
    }

    init(seed: UInt64, installBudgetPerTick: Int, ceilings: Ceilings, workers: Int) throws {
        guard (1...Self.maxInstallsPerTick).contains(installBudgetPerTick) else {
            throw StreamedWorldError.invalidInstallBudget(installBudgetPerTick)
        }
        simulation = try Simulation(seed: seed, streamingWorldRect: Self.worldChunks, workers: workers)
        generator = StreamedWorldGenerator(seed: seed)
        self.installBudgetPerTick = installBudgetPerTick
        self.ceilings = ceilings
    }

    /// Workers of the phased material pass; results do not depend on it.
    public var workerCount: Int {
        guard let count = simulation.schedule.phasedWorkerCount else {
            preconditionFailure("streamed simulation is always phased")
        }
        return count
    }

    // MARK: Queries

    /// The chunks within Chebyshev `radius` of the focus cell's chunk,
    /// clipped to `worldChunks`.
    public static func chunkWindow(around focus: CellPosition, radius: Int) -> ChunkRegion {
        let center = ChunkPosition(cell: focus)
        return ChunkRegion(
            x: max(worldChunks.x.lowerBound, center.x - radius)...min(worldChunks.x.upperBound, center.x + radius),
            y: max(worldChunks.y.lowerBound, center.y - radius)...min(worldChunks.y.upperBound, center.y + radius))
    }

    /// Chebyshev gap from `chunk` to `region`: 0 inside, else the larger per-axis
    /// distance to the region's nearest column/row. Saturates at Int.max.
    public static func chunkGap(_ chunk: ChunkPosition, to region: ChunkRegion) -> Int {
        func axisGap(_ coordinate: Int, _ range: ClosedRange<Int>) -> UInt {
            if coordinate < range.lowerBound {
                return UInt(bitPattern: range.lowerBound) &- UInt(bitPattern: coordinate)
            }
            if coordinate > range.upperBound {
                return UInt(bitPattern: coordinate) &- UInt(bitPattern: range.upperBound)
            }
            return 0
        }
        let gap = max(axisGap(chunk.x, region.x), axisGap(chunk.y, region.y))
        return gap > UInt(Int.max) ? Int.max : Int(gap)
    }

    /// The chunks the next tick simulates; nil before the first step.
    public var simulatedRegion: ChunkRegion? {
        focus.map { Self.chunkWindow(around: $0, radius: Self.simulatedRadius) }
    }

    public var currentTick: UInt64 { simulation.currentTick }

    /// The published state: resident allocated chunks only.
    public var snapshot: SimulationSnapshot { simulation.snapshot }

    public var residentChunks: Set<ChunkPosition> { simulation.residentChunks }

    public func isResident(_ chunk: ChunkPosition) -> Bool { simulation.isResident(chunk) }

    public var stats: Stats {
        let resident = simulation.residentChunks
        var generationChunks = Set<ChunkPosition>()
        for position in resident {
            generationChunks.insert(Self.generationChunk(of: position))
        }
        var backlog = 0
        if let focus {
            let wanted = Self.chunkWindow(around: focus, radius: Self.wantedRadius)
            for y in wanted.y {
                for x in wanted.x where !resident.contains(ChunkPosition(x: x, y: y)) {
                    backlog += 1
                }
            }
        }
        return Stats(residentGenerationChunks: generationChunks.count,
                     residentSimulationChunks: resident.count,
                     allocatedSimulationChunks: simulation.allocatedChunkCount,
                     residentCells: resident.count * SimulationGrid.cellCount,
                     storedModifiedChunks: store.count,
                     installBacklog: backlog,
                     actingCellsInSimulatedRegion: simulatedRegion.map { simulation.actingCellCount(in: $0) } ?? 0)
    }

    /// Acting cells (cells whose material draws on the random stream every
    /// tick, resting or not) of the chunks of `snapshot` inside `region`, or
    /// of every chunk when `region` is nil. The tick-cost input of the
    /// acting-cell budget; reads only the published snapshot.
    public static func actingCellCount(in snapshot: SimulationSnapshot, region: ChunkRegion?) -> Int {
        var count = 0
        for position in snapshot.chunks.fullKeys where region?.contains(position) ?? true {
            guard let chunk = snapshot.chunks.chunk(at: position) else { continue }
            for material in chunk.cells where MaterialBehavior.acts(for: material) {
                count += 1
            }
        }
        return count
    }

    // MARK: Streaming steps

    /// Jumps to `focus`: evicts every chunk beyond `keepRadius` and installs
    /// every wanted chunk at once, without a budget and without a tick (the
    /// loading step). Rejected while material commands, explosions or brush
    /// work are queued: a queued write for an evicted chunk would be lost.
    /// Those are the only queued writes it rejects; an in-flight
    /// projectile is an entity, and after a jump its writes to cells that are
    /// no longer resident are dropped like any write outside residency.
    public mutating func recenter(on focus: CellPosition) throws -> StepReport {
        try Self.validateInWorld(focus)
        guard simulation.pendingCommands.isEmpty, simulation.pendingExplosions.isEmpty,
              !simulation.hasPendingBrushWork else {
            throw StreamedWorldError.commandsPending
        }
        let plan = try plan(focus: focus, installBudget: nil)
        return apply(plan)
    }

    /// One tick: simulates the region around the current focus, then evicts
    /// and installs (within the budget) around the new `focus`. Throws before
    /// any change.
    public mutating func advance(focus: CellPosition) throws -> StepReport {
        guard let previous = self.focus else { throw StreamedWorldError.notStarted }
        try Self.validateStep(from: previous, to: focus)
        // The plan reads only residency, the store and the generator, none of
        // which the tick changes, so it stays valid after the tick.
        let plan = try plan(focus: focus, installBudget: installBudgetPerTick)
        try simulation.advance(activeChunks: Self.chunkWindow(around: previous, radius: Self.simulatedRadius))
        return apply(plan)
    }

    /// One streaming step without a tick; allowed on a fresh world.
    public mutating func stream(focus: CellPosition) throws -> StepReport {
        if let previous = self.focus {
            try Self.validateStep(from: previous, to: focus)
        } else {
            try Self.validateInWorld(focus)
        }
        let plan = try plan(focus: focus, installBudget: installBudgetPerTick)
        return apply(plan)
    }

    // MARK: Priority-driven streaming steps

    /// Jumps to `focus` driven by the camera: evicts every resident chunk
    /// farther than `priorityKeepGap` from `visible` and installs every
    /// in-world `.critical` and `.high` chunk of `priorities` within
    /// `priorityLoadGap` of it at once, without a budget and without a tick.
    /// `visible` must hold the focus chunk and stay within `visibleRadius`
    /// chunks of it; every in-world chunk of `visible` must be `.critical`.
    /// Rejected while material commands, explosions or brush work are queued,
    /// like `recenter(on:)`.
    public mutating func recenter(on focus: CellPosition, visible: ChunkRegion,
                                  priorities: [ChunkPosition: ChunkPriority]) throws -> StepReport {
        try Self.validateInWorld(focus)
        guard simulation.pendingCommands.isEmpty, simulation.pendingExplosions.isEmpty,
              !simulation.hasPendingBrushWork else {
            throw StreamedWorldError.commandsPending
        }
        try Self.validateVisible(visible, focus: focus)
        try Self.validatePriorities(priorities, visible: visible)
        let plan = try priorityPlan(focus: focus, visible: visible, priorities: priorities, installBudget: nil)
        return apply(plan)
    }

    /// One tick driven by the camera: simulates the region around the current
    /// focus, then evicts and installs (at most `maxPriorityInstallsPerTick`)
    /// by the priority rule around the new `visible` range. Throws before any
    /// change.
    public mutating func advance(focus: CellPosition, visible: ChunkRegion,
                                 priorities: [ChunkPosition: ChunkPriority]) throws -> StepReport {
        guard let previous = self.focus else { throw StreamedWorldError.notStarted }
        try Self.validateStep(from: previous, to: focus)
        try Self.validateVisible(visible, focus: focus)
        try Self.validatePriorities(priorities, visible: visible)
        // The plan reads only residency and its inputs, which the tick does
        // not change, so it stays valid after the tick.
        let plan = try priorityPlan(focus: focus, visible: visible, priorities: priorities,
                                    installBudget: Self.maxPriorityInstallsPerTick)
        try simulation.advance(activeChunks: Self.chunkWindow(around: previous, radius: Self.simulatedRadius))
        return apply(plan)
    }

    /// One priority-driven streaming step without a tick; allowed on a fresh
    /// world.
    public mutating func stream(focus: CellPosition, visible: ChunkRegion,
                                priorities: [ChunkPosition: ChunkPriority]) throws -> StepReport {
        if let previous = self.focus {
            try Self.validateStep(from: previous, to: focus)
        } else {
            try Self.validateInWorld(focus)
        }
        try Self.validateVisible(visible, focus: focus)
        try Self.validatePriorities(priorities, visible: visible)
        let plan = try priorityPlan(focus: focus, visible: visible, priorities: priorities,
                                    installBudget: Self.maxPriorityInstallsPerTick)
        return apply(plan)
    }

    // MARK: Writers

    /// Queues a command for the next tick at a resident cell.
    public mutating func enqueue(_ command: SimulationCommand) throws {
        guard command.tick == currentTick &+ 1 else {
            throw StreamedWorldError.commandTickNotNext(command.tick)
        }
        try requireResident(command.position)
        try simulation.enqueue(command)
    }

    /// Queues a brush stroke for the next tick. Cells outside
    /// `simulatedRegion` are not written.
    public mutating func enqueuePaintStroke(from start: CellPosition, to end: CellPosition, radius: Int,
                                            material: Material, characterBody: CellRect? = nil,
                                            tick: UInt64) throws {
        guard tick == currentTick &+ 1 else {
            throw StreamedWorldError.commandTickNotNext(tick)
        }
        guard let region = simulatedRegion else { throw StreamedWorldError.notStarted }
        try simulation.enqueuePaintStroke(PaintStroke(from: start, to: end, radius: radius, material: material,
                                                      clip: region, characterBody: characterBody), tick: tick)
    }

    /// Queues a painted blast for the next tick at a resident cell. Returns
    /// `false` when one is already queued for that tick.
    @discardableResult
    public mutating func enqueuePaintedBlast(center: CellPosition, radius: Int, tick: UInt64) throws -> Bool {
        guard tick == currentTick &+ 1 else {
            throw StreamedWorldError.commandTickNotNext(tick)
        }
        try requireResident(center)
        return try simulation.enqueuePaintedBlast(center: center, radius: radius, tick: tick)
    }

    /// Spawns a projectile from a resident origin; returns its id (0 when the
    /// blueprint cannot fly).
    public mutating func spawnProjectile(blueprint: ProjectileBlueprint, origin: CellPosition,
                                         target: CellPosition, owner: ProjectileOwner = .world) throws -> UInt64 {
        try requireResident(origin)
        return simulation.spawnProjectile(blueprint: blueprint, origin: origin, target: target, owner: owner)
    }

    /// Queues an explosion centered on a resident cell for the next tick.
    mutating func queueExplosion(_ input: ExplosionInput) throws {
        try requireResident(input.center)
        simulation.pendingExplosions.append(input)
    }

    /// Removes sand at a resident cell between ticks (the dig writer).
    mutating func excavateSand(at cell: CellPosition) throws {
        try requireResident(cell)
        simulation.excavateSand(at: cell)
    }

    // MARK: Planning and applying

    private static func generationChunk(of position: ChunkPosition) -> ChunkPosition {
        ChunkPosition(x: position.x >> 3, y: position.y >> 3)
    }

    private static func distance(_ position: ChunkPosition, _ center: ChunkPosition) -> Int {
        max(abs(position.x - center.x), abs(position.y - center.y))
    }

    private static func validateInWorld(_ focus: CellPosition) throws {
        guard (worldCells.minX...worldCells.maxX).contains(focus.x),
              (worldCells.minY...worldCells.maxY).contains(focus.y) else {
            throw StreamedWorldError.focusOutsideWorld(focus)
        }
    }

    private static func validateStep(from previous: CellPosition, to focus: CellPosition) throws {
        try validateInWorld(focus)
        guard abs(focus.x - previous.x) <= maxFocusStepPerTick,
              abs(focus.y - previous.y) <= maxFocusStepPerTick else {
            throw StreamedWorldError.focusStepTooLarge(from: previous, to: focus)
        }
    }

    /// `visible` holds the (in-world) focus chunk and stays within
    /// `visibleRadius` chunks of it on both axes, unclipped.
    private static func validateVisible(_ visible: ChunkRegion, focus: CellPosition) throws {
        let center = ChunkPosition(cell: focus)
        guard visible.contains(center),
              visible.x.lowerBound >= center.x - visibleRadius, visible.x.upperBound <= center.x + visibleRadius,
              visible.y.lowerBound >= center.y - visibleRadius, visible.y.upperBound <= center.y + visibleRadius else {
            throw StreamedWorldError.invalidVisibleRegion(visible)
        }
    }

    /// Every in-world chunk of a validated `visible` is `.critical` in
    /// `priorities`; reports the first offender in (y, x) order.
    private static func validatePriorities(_ priorities: [ChunkPosition: ChunkPriority],
                                           visible: ChunkRegion) throws {
        let world = worldChunks
        for y in max(visible.y.lowerBound, world.y.lowerBound)...min(visible.y.upperBound, world.y.upperBound) {
            for x in max(visible.x.lowerBound, world.x.lowerBound)...min(visible.x.upperBound, world.x.upperBound) {
                let position = ChunkPosition(x: x, y: y)
                guard priorities[position] == .critical else {
                    throw StreamedWorldError.visibleChunkNotCritical(position)
                }
            }
        }
    }

    private func requireResident(_ cell: CellPosition) throws {
        guard Self.worldChunks.contains(ChunkPosition(cell: cell)),
              simulation.isResident(ChunkPosition(cell: cell)) else {
            throw StreamedWorldError.positionNotResident(cell)
        }
    }

    /// Evictions beyond `keepRadius` in (y, x) order and missing wanted chunks
    /// in (distance, y, x) order, truncated to `installBudget` (all when nil).
    /// Throws `ceilingExceeded` when the resulting resident set would break a
    /// ceiling. Mutates nothing.
    private func plan(focus: CellPosition, installBudget: Int?) throws -> Plan {
        let center = ChunkPosition(cell: focus)
        let resident = simulation.residentChunks
        var evictions: [ChunkPosition] = []
        for position in resident where Self.distance(position, center) > Self.keepRadius {
            evictions.append(position)
        }
        evictions.sort { ($0.y, $0.x) < ($1.y, $1.x) }

        let wanted = Self.chunkWindow(around: focus, radius: Self.wantedRadius)
        var missing: [ChunkPosition] = []
        for y in wanted.y {
            for x in wanted.x where !resident.contains(ChunkPosition(x: x, y: y)) {
                missing.append(ChunkPosition(x: x, y: y))
            }
        }
        missing.sort {
            (Self.distance($0, center), $0.y, $0.x) < (Self.distance($1, center), $1.y, $1.x)
        }
        let installs = installBudget.map { Array(missing.prefix($0)) } ?? missing
        return try checkedPlan(focus: focus, evictions: evictions, installs: installs)
    }

    /// Evictions of resident chunks farther than `priorityKeepGap` from
    /// `visible` in (y, x) order, and the in-world, non-resident `.critical`
    /// and `.high` chunks of `priorities` within `priorityLoadGap` of it in
    /// (priority, gap, y, x) order, truncated to `installBudget` (all when
    /// nil). Other entries are ignored whatever the map says. Throws
    /// `ceilingExceeded` like `plan(focus:installBudget:)`. Mutates nothing.
    private func priorityPlan(focus: CellPosition, visible: ChunkRegion,
                              priorities: [ChunkPosition: ChunkPriority], installBudget: Int?) throws -> Plan {
        let resident = simulation.residentChunks
        var evictions: [ChunkPosition] = []
        for position in resident where Self.chunkGap(position, to: visible) > Self.priorityKeepGap {
            evictions.append(position)
        }
        evictions.sort { ($0.y, $0.x) < ($1.y, $1.x) }

        var wanted: [(rank: Int, gap: Int, position: ChunkPosition)] = []
        for (position, priority) in priorities {
            let rank: Int
            switch priority {
            case .critical: rank = 0
            case .high: rank = 1
            case .low, .frozen: continue
            }
            guard Self.worldChunks.contains(position), !resident.contains(position) else { continue }
            let gap = Self.chunkGap(position, to: visible)
            guard gap <= Self.priorityLoadGap else { continue }
            wanted.append((rank, gap, position))
        }
        wanted.sort {
            ($0.rank, $0.gap, $0.position.y, $0.position.x) < ($1.rank, $1.gap, $1.position.y, $1.position.x)
        }
        let ordered = wanted.map(\.position)
        let installs = installBudget.map { Array(ordered.prefix($0)) } ?? ordered
        return try checkedPlan(focus: focus, evictions: evictions, installs: installs)
    }

    /// The plan of `evictions` and `installs` around `focus`, or
    /// `ceilingExceeded` when the resulting resident set would break a
    /// ceiling. Mutates nothing.
    private func checkedPlan(focus: CellPosition, evictions: [ChunkPosition],
                             installs: [ChunkPosition]) throws -> Plan {
        let resident = simulation.residentChunks
        let evicted = Set(evictions)
        var generationChunks = Set<ChunkPosition>()
        for position in resident where !evicted.contains(position) {
            generationChunks.insert(Self.generationChunk(of: position))
        }
        for position in installs {
            generationChunks.insert(Self.generationChunk(of: position))
        }
        let simulationChunks = resident.count - evictions.count + installs.count
        let cells = simulationChunks * SimulationGrid.cellCount
        guard generationChunks.count <= ceilings.generationChunks,
              simulationChunks <= ceilings.simulationChunks,
              cells <= ceilings.cells else {
            let current = stats
            throw StreamedWorldError.ceilingExceeded(Stats(
                residentGenerationChunks: generationChunks.count,
                residentSimulationChunks: simulationChunks,
                allocatedSimulationChunks: current.allocatedSimulationChunks,
                residentCells: cells,
                storedModifiedChunks: current.storedModifiedChunks,
                installBacklog: current.installBacklog,
                actingCellsInSimulatedRegion: current.actingCellsInSimulatedRegion))
        }
        return Plan(focus: focus, evictions: evictions, installs: installs)
    }

    /// Applies a validated plan. Its residency calls cannot fail (the plan
    /// checked every position against the current residency, and stored
    /// content is normalized), so a failure is an invariant violation and
    /// stops the process instead of leaving a half-applied step.
    private mutating func apply(_ plan: Plan) -> StepReport {
        var stored: [ChunkPosition] = []
        for position in plan.evictions {
            let removed: Simulation.RemovedChunk
            do {
                removed = try simulation.removeResidentChunk(at: position)
            } catch {
                preconditionFailure("planned eviction of \(position) failed: \(error)")
            }
            guard removed.externallyModified else { continue }
            let content = removed.content ?? ChunkSnapshot(
                position: position, cells: [Material](repeating: .empty, count: SimulationGrid.cellCount))
            store.insert(StreamedResidency.normalized(content))
            stored.append(position)
        }
        var fromStore: [ChunkPosition] = []
        for position in plan.installs {
            do {
                if let content = store.remove(at: position) {
                    try simulation.installResidentChunk(content, externallyModified: true)
                    fromStore.append(position)
                } else {
                    try simulation.installResidentChunk(generator.simulationChunkContent(at: position),
                                                        externallyModified: false)
                }
            } catch {
                preconditionFailure("planned install of \(position) failed: \(error)")
            }
        }
        focus = plan.focus
        return StepReport(installed: plan.installs, installedFromStore: fromStore,
                          evicted: plan.evictions, stored: stored, stats: stats)
    }
}

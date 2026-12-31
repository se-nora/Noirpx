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
/// chunk regenerates. Past the store's bound, the stored chunk farthest from
/// the focus is forgotten and regenerates too.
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
/// With `pregeneration` (the default), `pregenerationWorkerCount` background
/// workers generate the chunks the next steps are likely to install, at most
/// `maxPregeneratedChunks` ahead; an install that does not come from the
/// store takes such a chunk, or generates it on the tick when none is ready.
/// The tick never waits for a worker, and results do not depend on
/// pre-generation or its timing (`pregenerationStats` counts both paths).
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
    /// Acting-cell budget of the simulated region on the phased schedule at
    /// the host worker count (2). The largest p95 tick time per acting cell of
    /// the cave scenes (`SimBenchmark --phased`, WORKERS=2, median of 5 runs)
    /// is 1.45 µs (`idle_cave`: 448 µs over 309 acting cells), so
    /// floor(5,000 / 1.45) = 3,448 acting cells fit the 5,000 µs material-pass
    /// share of the 8 ms tick budget; rounded down to a multiple of 256 (at
    /// most 16,384) that is 3,328. These are host wall-clock figures on an
    /// Apple M3 under load, not iPhone evidence (the streaming benchmarks
    /// judge the tick in retired instructions); the per-run samples are in
    /// the PLAN.md baseline row "`SimBenchmark --phased` acting-cell budget
    /// measurement". The generator's pocket density keeps every sampled
    /// region under 3/4 of it.
    public static let maxActingCellsInSimulatedRegion = 3_328
    /// Largest Chebyshev gap, in chunks, from the visible range at which a
    /// .critical or .high chunk is installed (ViewportTracker's high band).
    public static let priorityLoadGap = 4
    /// Resident chunks whose gap to the visible range exceeds this are evicted.
    public static let priorityKeepGap = 5
    /// Install cap of priority-driven steps (visibility inequality, §6).
    public static let maxPriorityInstallsPerTick = 8
    /// Most chunks pre-generated ahead (cached plus in flight): 64 × 86,016
    /// bytes of chunk content (4,096 cells × 21 bytes) = 5.25 MiB, outside
    /// the residency ceilings.
    public static let maxPregeneratedChunks = 64
    /// Background workers that pre-generate chunks.
    public static let pregenerationWorkerCount = 2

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
        /// Stored chunks forgotten over the store's bound so far
        /// (`ModifiedChunkStore.revertedCount`).
        public let revertedModifiedChunks: Int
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

    /// What background pre-generation did. Counts outside `Stats` and
    /// `StepReport`: they depend on worker timing, which results never do.
    public struct PregenerationStats: Equatable, Sendable {
        /// Whether background workers pre-generate chunks.
        public let enabled: Bool
        /// Installs generated on the tick since the world was made.
        public let tickGeneratedChunks: Int
        /// Installs taken from the pre-generation cache since the world was made.
        public let cacheHits: Int
        /// The installs of the last step generated on the tick, in install order.
        public let lastStepTickGenerated: [ChunkPosition]
        /// Chunks cached now; 0 when disabled, like the fields below.
        public let cachedChunks: Int
        /// Most chunks cached at once.
        public let peakCachedChunks: Int
        /// Worker results put into the cache.
        public let workerGenerations: Int
        /// Worker results dropped because their chunk was no longer wanted.
        public let discardedGenerations: Int
    }

    /// Residency ceilings a plan must respect and the modified-chunk store's
    /// bound; the shipped values are the public constants, and tests lower
    /// them to reach `ceilingExceeded` or a revert.
    struct Ceilings: Equatable {
        var generationChunks: Int
        var simulationChunks: Int
        var cells: Int
        var storedChunks: Int = ModifiedChunkStore.shippedBound

        static let shipped = Ceilings(generationChunks: StreamedWorld.maxResidentGenerationChunks,
                                      simulationChunks: StreamedWorld.maxResidentSimulationChunks,
                                      cells: StreamedWorld.maxResidentCells,
                                      storedChunks: ModifiedChunkStore.shippedBound)
    }

    /// What a resident set occupies, in the units of the residency ceilings.
    private struct Footprint {
        let generationChunks: Int
        let simulationChunks: Int
        let cells: Int

        init(_ resident: some Collection<ChunkPosition>) {
            var generation = Set<ChunkPosition>()
            for position in resident {
                generation.insert(StreamedWorld.generationChunk(of: position))
            }
            generationChunks = generation.count
            simulationChunks = resident.count
            cells = resident.count * SimulationGrid.cellCount
        }

        func fits(_ ceilings: Ceilings) -> Bool {
            generationChunks <= ceilings.generationChunks
                && simulationChunks <= ceilings.simulationChunks
                && cells <= ceilings.cells
        }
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
    public private(set) var store: ModifiedChunkStore
    /// The focus cell of the last step; nil until the first `recenter` or `stream`.
    public private(set) var focus: CellPosition?
    /// Background pre-generation; nil when disabled. Copies of the world
    /// share it, and releasing the last copy stops its workers.
    /// Two stepped copies replace each other's requests and share its workers
    /// and cache, with their counters; same results.
    let pregenerator: ChunkPregenerator?
    private var tickGeneratedChunks = 0
    private var cacheHits = 0
    private var lastStepTickGenerated: [ChunkPosition] = []
    /// Creature spawn plans of resident chunks: from the pre-generation cache
    /// at install, or from the first `creatureSpawns(in:)`; dropped at eviction.
    private var creatureSpawnPlans: [ChunkPosition: [StreamedCreatureSpawn]] = [:]
    /// Per-axis sign (-1, 0 or 1) of the last focus movement on that axis;
    /// (0, 0) after a jump. Pre-generation reaches ahead on its non-zero axes.
    private var travelDirection = (x: 0, y: 0)

    /// An empty world: nothing resident, nothing allocated. Its material pass
    /// runs the phased schedule on `workers` workers, and with
    /// `pregeneration` background workers pre-generate chunks.
    /// - Throws: `StreamedWorldError.invalidInstallBudget` unless
    ///   `1...maxInstallsPerTick` contains `installBudgetPerTick`, then
    ///   `SimulationError.invalidWorkerCount` unless
    ///   `1...SimulationSchedule.maximumWorkerCount` contains `workers`.
    public init(seed: UInt64, installBudgetPerTick: Int = maxInstallsPerTick, workers: Int = 1,
                pregeneration: Bool = true) throws {
        try self.init(seed: seed, installBudgetPerTick: installBudgetPerTick, ceilings: .shipped, workers: workers,
                      pregeneration: pregeneration)
    }

    /// `pregenerationCapacity` (at least 1) replaces `maxPregeneratedChunks`.
    init(seed: UInt64, installBudgetPerTick: Int, ceilings: Ceilings, workers: Int, pregeneration: Bool = true,
         pregenerationCapacity: Int = maxPregeneratedChunks) throws {
        guard (1...Self.maxInstallsPerTick).contains(installBudgetPerTick) else {
            throw StreamedWorldError.invalidInstallBudget(installBudgetPerTick)
        }
        precondition(pregenerationCapacity >= 1, "pre-generation capacity must be at least 1")
        simulation = try Simulation(seed: seed, streamingWorldRect: Self.worldChunks, workers: workers)
        generator = StreamedWorldGenerator(seed: seed)
        simulation.ambientField = .streamedBands(generator)
        self.installBudgetPerTick = installBudgetPerTick
        self.ceilings = ceilings
        store = ModifiedChunkStore(bound: ceilings.storedChunks)
        pregenerator = pregeneration
            ? ChunkPregenerator(generator: generator, capacity: pregenerationCapacity,
                                maxWorkers: Self.pregenerationWorkerCount)
            : nil
    }

    /// Workers of the phased material pass; results do not depend on it.
    public var workerCount: Int { simulation.schedule.phasedWorkerCount }

    /// A world restored from a streamed run save, built as
    /// `init(seed:workers:)` builds one (shipped ceilings and install budget,
    /// phased pass on `workers` workers, fresh pre-generation): after `tick`
    /// completed ticks with random state `randomState`, installs `resident`
    /// in order (`content` nil installs the generated chunk), queues
    /// `commands` in order, takes `store`, `focus` and `debris` as they are
    /// and publishes `chunkFlows` until the first completed tick. The caller
    /// validated residency, the store's bound, the focus, the flows and the
    /// debris.
    /// - Throws: `SimulationError.invalidWorkerCount` unless
    ///   `1...SimulationSchedule.maximumWorkerCount` contains `workers`; an
    ///   install or enqueue error as is.
    init(restoringSeed seed: UInt64, workers: Int, tick: UInt64, randomState: UInt64,
         resident: [(position: ChunkPosition, externallyModified: Bool, content: ChunkSnapshot?)],
         commands: [SimulationCommand], store: ModifiedChunkStore, focus: CellPosition,
         chunkFlows: [ChunkPosition: FlowVelocity] = [:], debris: DebrisState = DebrisState()) throws {
        simulation = try Simulation(restoringStreamedSeed: seed, worldRect: Self.worldChunks, workers: workers,
                                    tick: tick, randomState: randomState)
        generator = StreamedWorldGenerator(seed: seed)
        simulation.ambientField = .streamedBands(generator)
        installBudgetPerTick = Self.maxInstallsPerTick
        ceilings = .shipped
        pregenerator = ChunkPregenerator(generator: generator, capacity: Self.maxPregeneratedChunks,
                                         maxWorkers: Self.pregenerationWorkerCount)
        self.store = store
        self.focus = focus
        for entry in resident {
            try simulation.installResidentChunk(entry.content ?? generator.simulationChunkContent(at: entry.position),
                                                externallyModified: entry.externallyModified)
        }
        for command in commands {
            try enqueue(command)
        }
        simulation.restoreChunkFlows(chunkFlows)
        simulation.restoreDebris(debris)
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

    /// Whether an external write touched the resident `chunk` since it was
    /// installed, or it was installed from the store.
    func isExternallyModified(_ chunk: ChunkPosition) -> Bool { simulation.isExternallyModified(chunk) }

    /// The character's body cells the next tick's projectile pass lets an
    /// owned shot through (`Simulation.ownerBodyCells`); `StreamedRun` sets
    /// it before every tick.
    internal var ownerBodyCells: Set<CellPosition> {
        get { simulation.ownerBodyCells }
        set { simulation.ownerBodyCells = newValue }
    }

    /// Runs `body` on the world's simulation between ticks: the streamed
    /// run's creature step, which reads the completed tick and queues writes
    /// for the next one.
    mutating func withSimulation<R>(_ body: (inout Simulation) -> R) -> R {
        body(&simulation)
    }

    /// `Simulation.spellCommandCount(at:)`.
    func spellCommandCount(at tick: UInt64) -> Int {
        simulation.spellCommandCount(at: tick)
    }

    /// `Simulation.discardNewestCommands(_:at:)`.
    mutating func discardNewestCommands(_ count: Int, at tick: UInt64) {
        simulation.discardNewestCommands(count, at: tick)
    }

    /// Drops every queued command, explosion and material throw
    /// (`Simulation.discardQueuedWrites`).
    mutating func discardQueuedWrites() {
        simulation.discardQueuedWrites()
    }

    /// `Simulation.queueMaterialThrow(_:)`.
    mutating func queueMaterialThrow(_ materialThrow: MaterialThrow) {
        simulation.queueMaterialThrow(materialThrow)
    }

    /// `generator.creatureSpawns(in: chunk)`, kept while `chunk` stays
    /// resident: a chunk installed from the pre-generation cache brings the
    /// plan its worker made with it, so the tick does not generate its
    /// terrain again.
    mutating func creatureSpawns(in chunk: ChunkPosition) -> [StreamedCreatureSpawn] {
        if let plan = creatureSpawnPlans[chunk] { return plan }
        let plan = generator.creatureSpawns(in: chunk)
        if isResident(chunk) {
            creatureSpawnPlans[chunk] = plan
        }
        return plan
    }

    /// Chunks holding a kept creature spawn plan.
    var creatureSpawnPlanChunks: Set<ChunkPosition> { Set(creatureSpawnPlans.keys) }

    /// `Simulation.phaseChangeCounts` of this world's simulation.
    public var phaseChangeCounts: PhaseChangeCounts { simulation.phaseChangeCounts }
    /// `Simulation.thermalExchangeCounts` of this world's simulation.
    public var thermalExchangeCounts: ThermalExchangeCounts { simulation.thermalExchangeCounts }

    public var stats: Stats {
        let resident = simulation.residentChunks
        let footprint = Footprint(resident)
        var backlog = 0
        if let focus {
            let wanted = Self.chunkWindow(around: focus, radius: Self.wantedRadius)
            for y in wanted.y {
                for x in wanted.x where !resident.contains(ChunkPosition(x: x, y: y)) {
                    backlog += 1
                }
            }
        }
        return Stats(residentGenerationChunks: footprint.generationChunks,
                     residentSimulationChunks: footprint.simulationChunks,
                     allocatedSimulationChunks: simulation.allocatedChunkCount,
                     residentCells: footprint.cells,
                     storedModifiedChunks: store.count,
                     revertedModifiedChunks: store.revertedCount,
                     installBacklog: backlog,
                     actingCellsInSimulatedRegion: simulatedRegion.map { simulation.actingCellCount(in: $0) } ?? 0)
    }

    /// Where this world's installs were generated and what its workers have
    /// done so far; for tests and measurement, as no plan reads it.
    public var pregenerationStats: PregenerationStats {
        let core = pregenerator?.core
        let counters = core?.counters ?? ChunkPregenerator.Counters()
        return PregenerationStats(enabled: core != nil,
                                  tickGeneratedChunks: tickGeneratedChunks,
                                  cacheHits: cacheHits,
                                  lastStepTickGenerated: lastStepTickGenerated,
                                  cachedChunks: core?.cachedChunkCount ?? 0,
                                  peakCachedChunks: counters.peakCachedChunks,
                                  workerGenerations: counters.workerGenerations,
                                  discardedGenerations: counters.discardedGenerations)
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
        let report = apply(plan)
        refreshPregeneration(previous: nil, priority: nil)
        return report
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
        let report = apply(plan)
        refreshPregeneration(previous: previous, priority: nil)
        return report
    }

    /// One streaming step without a tick; allowed on a fresh world.
    public mutating func stream(focus: CellPosition) throws -> StepReport {
        let previous = self.focus
        if let previous {
            try Self.validateStep(from: previous, to: focus)
        } else {
            try Self.validateInWorld(focus)
        }
        let plan = try plan(focus: focus, installBudget: installBudgetPerTick)
        let report = apply(plan)
        refreshPregeneration(previous: previous, priority: nil)
        return report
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
        let report = apply(plan)
        refreshPregeneration(previous: nil, priority: (visible, priorities))
        return report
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
        let report = apply(plan)
        refreshPregeneration(previous: previous, priority: (visible, priorities))
        return report
    }

    /// One priority-driven streaming step without a tick; allowed on a fresh
    /// world.
    public mutating func stream(focus: CellPosition, visible: ChunkRegion,
                                priorities: [ChunkPosition: ChunkPriority]) throws -> StepReport {
        let previous = self.focus
        if let previous {
            try Self.validateStep(from: previous, to: focus)
        } else {
            try Self.validateInWorld(focus)
        }
        try Self.validateVisible(visible, focus: focus)
        try Self.validatePriorities(priorities, visible: visible)
        let plan = try priorityPlan(focus: focus, visible: visible, priorities: priorities,
                                    installBudget: Self.maxPriorityInstallsPerTick)
        let report = apply(plan)
        refreshPregeneration(previous: previous, priority: (visible, priorities))
        return report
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

    /// Whether the distinct chunks `resident` stay within the generation-chunk,
    /// simulation-chunk and cell ceilings: the rule every plan passes.
    static func fitsCeilings(_ resident: some Collection<ChunkPosition>, _ ceilings: Ceilings) -> Bool {
        Footprint(resident).fits(ceilings)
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

        let missing = Self.missingWanted(around: focus, resident: resident)
        let installs = installBudget.map { Array(missing.prefix($0)) } ?? missing
        return try checkedPlan(focus: focus, evictions: evictions, installs: installs)
    }

    /// The chunks within `wantedRadius` of `focus` missing from `resident`,
    /// in (distance, y, x) order.
    private static func missingWanted(around focus: CellPosition, resident: Set<ChunkPosition>) -> [ChunkPosition] {
        let center = ChunkPosition(cell: focus)
        let wanted = chunkWindow(around: focus, radius: wantedRadius)
        var missing: [ChunkPosition] = []
        for y in wanted.y {
            for x in wanted.x where !resident.contains(ChunkPosition(x: x, y: y)) {
                missing.append(ChunkPosition(x: x, y: y))
            }
        }
        missing.sort {
            (distance($0, center), $0.y, $0.x) < (distance($1, center), $1.y, $1.x)
        }
        return missing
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

        let ordered = Self.missingPriority(visible: visible, priorities: priorities, resident: resident)
        let installs = installBudget.map { Array(ordered.prefix($0)) } ?? ordered
        return try checkedPlan(focus: focus, evictions: evictions, installs: installs)
    }

    /// The in-world `.critical` and `.high` chunks of `priorities` within
    /// `priorityLoadGap` of `visible` missing from `resident`, in
    /// (priority, gap, y, x) order.
    private static func missingPriority(visible: ChunkRegion, priorities: [ChunkPosition: ChunkPriority],
                                        resident: Set<ChunkPosition>) -> [ChunkPosition] {
        var wanted: [(rank: Int, gap: Int, position: ChunkPosition)] = []
        for (position, priority) in priorities {
            let rank: Int
            switch priority {
            case .critical: rank = 0
            case .high: rank = 1
            case .low, .frozen: continue
            }
            guard worldChunks.contains(position), !resident.contains(position) else { continue }
            let gap = chunkGap(position, to: visible)
            guard gap <= priorityLoadGap else { continue }
            wanted.append((rank, gap, position))
        }
        wanted.sort {
            ($0.rank, $0.gap, $0.position.y, $0.position.x) < ($1.rank, $1.gap, $1.position.y, $1.position.x)
        }
        return wanted.map(\.position)
    }

    /// The plan of `evictions` and `installs` around `focus`, or
    /// `ceilingExceeded` when the resulting resident set would break a
    /// ceiling. Mutates nothing.
    private func checkedPlan(focus: CellPosition, evictions: [ChunkPosition],
                             installs: [ChunkPosition]) throws -> Plan {
        // Evictions are resident and installs are not, so the planned set
        // holds resident - evictions + installs chunks.
        var planned = simulation.residentChunks
        planned.subtract(evictions)
        planned.formUnion(installs)
        guard Self.fitsCeilings(planned, ceilings) else {
            let footprint = Footprint(planned)
            let current = stats
            throw StreamedWorldError.ceilingExceeded(Stats(
                residentGenerationChunks: footprint.generationChunks,
                residentSimulationChunks: footprint.simulationChunks,
                allocatedSimulationChunks: current.allocatedSimulationChunks,
                residentCells: footprint.cells,
                storedModifiedChunks: current.storedModifiedChunks,
                revertedModifiedChunks: current.revertedModifiedChunks,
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
            creatureSpawnPlans[position] = nil
            guard removed.externallyModified else { continue }
            let content = removed.content ?? ChunkSnapshot(
                position: position, cells: [Material](repeating: .empty, count: SimulationGrid.cellCount))
            store.insert(StreamedResidency.normalized(content))
            stored.append(position)
        }
        var fromStore: [ChunkPosition] = []
        lastStepTickGenerated = []
        for position in plan.installs {
            do {
                if let content = store.remove(at: position) {
                    try simulation.installResidentChunk(content, externallyModified: true)
                    fromStore.append(position)
                } else if let generated = pregenerator?.core.take(position) {
                    try simulation.installResidentChunk(generated.content, externallyModified: false)
                    creatureSpawnPlans[position] = generated.creatureSpawns
                    cacheHits += 1
                } else {
                    try simulation.installResidentChunk(generator.simulationChunkContent(at: position),
                                                        externallyModified: false)
                    tickGeneratedChunks += 1
                    lastStepTickGenerated.append(position)
                }
            } catch {
                preconditionFailure("planned install of \(position) failed: \(error)")
            }
        }
        // After the installs, so a chunk installed from the store this step
        // makes room before anything is forgotten.
        store.revertOverflow(focusChunk: ChunkPosition(cell: plan.focus))
        focus = plan.focus
        return StepReport(installed: plan.installs, installedFromStore: fromStore,
                          evicted: plan.evictions, stored: stored, stats: stats)
    }

    // MARK: Background pre-generation

    /// After a step: updates the travel direction from `previous` (nil after
    /// a jump: a recenter, or a stream on a fresh world) to the new focus and
    /// requests the chunks the next steps are likely to install, most wanted
    /// first. For a focus step (`priority` nil) those are the missing wanted
    /// chunks in plan order, then the chunks at Chebyshev distance
    /// `wantedRadius + 1` on the leading sides; for a priority step, the
    /// missing `.critical` and `.high` chunks within `priorityLoadGap` in plan
    /// order, then the chunks at gap `priorityKeepGap` on the leading sides.
    /// Both lie inside the keep range. For focus steps, at
    /// `maxFocusStepPerTick` cells per tick the next step's load band lies
    /// within this step's band and leading edge; a priority step takes its
    /// visible range and priorities from the caller, so there it is not
    /// guaranteed (a miss only means that chunk is generated on the tick).
    /// Never requests a resident, stored or out-of-world chunk.
    /// Reads residency, the store and the step inputs; no plan reads what it
    /// writes.
    private mutating func refreshPregeneration(previous: CellPosition?,
                                               priority: (visible: ChunkRegion,
                                                          priorities: [ChunkPosition: ChunkPriority])?) {
        guard let pregenerator, let focus else { return }
        if let previous {
            let dx = (focus.x - previous.x).signum()
            let dy = (focus.y - previous.y).signum()
            travelDirection = (x: dx != 0 ? dx : travelDirection.x, y: dy != 0 ? dy : travelDirection.y)
        } else {
            travelDirection = (x: 0, y: 0)
        }
        let resident = simulation.residentChunks
        let band: [ChunkPosition]
        let ahead: ChunkRegion
        if let priority {
            band = Self.missingPriority(visible: priority.visible, priorities: priority.priorities, resident: resident)
            let visible = priority.visible
            let gap = Self.priorityKeepGap
            ahead = ChunkRegion(x: (visible.x.lowerBound - gap)...(visible.x.upperBound + gap),
                                y: (visible.y.lowerBound - gap)...(visible.y.upperBound + gap))
        } else {
            band = Self.missingWanted(around: focus, resident: resident)
            let center = ChunkPosition(cell: focus)
            let radius = Self.wantedRadius + 1
            ahead = ChunkRegion(x: (center.x - radius)...(center.x + radius),
                                y: (center.y - radius)...(center.y + radius))
        }
        var requests = band.filter { store.chunk(at: $0) == nil }
        for position in Self.leadingEdge(of: ahead, direction: travelDirection)
        where Self.worldChunks.contains(position) && !resident.contains(position) && store.chunk(at: position) == nil {
            requests.append(position)
        }
        pregenerator.core.update(requests: requests)
    }

    /// The border chunks of `region` on the sides `direction` points to, in
    /// (y, x) order; a corner once when both axes lead, none for (0, 0).
    private static func leadingEdge(of region: ChunkRegion, direction: (x: Int, y: Int)) -> [ChunkPosition] {
        var edge: [ChunkPosition] = []
        for y in region.y {
            if (direction.y > 0 && y == region.y.upperBound) || (direction.y < 0 && y == region.y.lowerBound) {
                for x in region.x {
                    edge.append(ChunkPosition(x: x, y: y))
                }
            } else if direction.x < 0 {
                edge.append(ChunkPosition(x: region.x.lowerBound, y: y))
            } else if direction.x > 0 {
                edge.append(ChunkPosition(x: region.x.upperBound, y: y))
            }
        }
        return edge
    }
}

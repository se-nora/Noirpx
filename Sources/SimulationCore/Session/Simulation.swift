import Darwin
import Dispatch

private func ordered(_ left: ChunkPosition, _ right: ChunkPosition) -> Bool {
    left.y == right.y ? left.x < right.x : left.y < right.y
}

/// The single owner of authoritative simulation state.
///
/// A copy shares chunk storage and the snapshot cache until its first advance
/// or cell write, when it takes its own chunk storage and an empty snapshot
/// cache. Draining dirty or removed chunks changes only the value's own sets.
/// Reading `snapshot` on an unmutated copy may refresh the shared cache; every
/// build checks it against the live chunks, so this never changes what another
/// copy publishes. A value and its unmutated copies must stay on one thread or
/// isolation domain (`Simulation` is not `Sendable`); `detachStorage()` frees a
/// copy from that.
public struct Simulation {
    /// One allocated chunk. Internal so the phased material pass
    /// (`PhasedChunkTable`) can address its arrays; only `Simulation` and the
    /// table's serial build, merge and commit touch it.
    final class SimulationChunk {
        var cells: COWArray<Material>
        var thermalStates: COWArray<ThermalCellState>
        var velocityYQ8: COWArray<Int32>
        var travelRemainderQ8: COWArray<Int32>
        var occupiedCount = 0
        var actingRows = [UInt64](repeating: 0, count: SimulationGrid.chunkSize)
        /// Number of occupied cells whose material `acts` (consumes RNG draws even when resting).
        /// Chunks with actingCellCount > 0 cannot sleep because resting acting cells
        /// still take their keyed draws each tick; skipping them would change the digest.
        var actingCellCount = 0
        /// Dirty rectangle in local cell coordinates (inclusive, clamped to [0, 63]).
        /// nil = chunk is asleep; skip it when collecting positions.
        var dirtyRect: ChunkRect? = nil
        /// The tick during which this chunk was last materially or thermally touched
        /// DURING `advance()`. Set when `isAdvancing == true`; compared against the
        /// completed tick at end-of-tick to decide whether the chunk stays awake or
        /// goes to sleep. Matches the former `touchedChunksThisTick` set semantics
        /// exactly (idempotent within a tick, invalidated when the tick advances).
        var lastTouchedTick: UInt64 = 0
        /// Per-cell moved stamp for the in-progress tick.
        /// Lazily allocated on first insert; size == SimulationGrid.cellCount.
        /// stamp[index] == currentTick means the cell was moved this tick.
        /// nil = no cells moved in this chunk this tick (not allocated).
        var movedStamp: [UInt64]? = nil
        /// Equals `Simulation.dirtyGeneration` while this chunk is already in `dirtyChunks`.
        var dirtyGeneration: UInt64 = 0
        /// The last tick whose phased pass held this chunk's arrays writable;
        /// 0 when none did.
        var phasedWritableTick: UInt64 = 0
        /// The last tick whose heat exchange pass held this chunk's arrays
        /// writable; 0 when none did.
        var heatExchangeWritableTick: UInt64 = 0
        /// Tile rows the heat exchange pass has to look at. Every thermal write
        /// sets its row; only a scan of the whole row clears it.
        var warmTileRows = WarmTileRows()
        /// The ambient temperatures of the chunk's tiles, from the simulation's
        /// `ambientField`: what every write and the heat exchange pass read.
        var tileAmbients: TileAmbients

        /// An empty chunk.
        convenience init(tileAmbients: TileAmbients) {
            self.init(cells: COWArray([Material](repeating: .empty, count: SimulationGrid.cellCount)),
                      thermalStates: COWArray([ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)),
                      velocityYQ8: COWArray([Int32](repeating: 0, count: SimulationGrid.cellCount)),
                      travelRemainderQ8: COWArray([Int32](repeating: 0, count: SimulationGrid.cellCount)),
                      tileAmbients: tileAmbients)
        }

        /// A chunk over existing buffers (shared until written); the caller
        /// sets the counts, acting rows and dirty rect.
        init(cells: COWArray<Material>, thermalStates: COWArray<ThermalCellState>,
             velocityYQ8: COWArray<Int32>, travelRemainderQ8: COWArray<Int32>, tileAmbients: TileAmbients) {
            self.cells = cells
            self.thermalStates = thermalStates
            self.velocityYQ8 = velocityYQ8
            self.travelRemainderQ8 = travelRemainderQ8
            self.tileAmbients = tileAmbients
        }

        /// A chunk with this chunk's state that shares its cell buffers until
        /// either writes (no spares). A new stored field must be copied here.
        func independentCopy() -> SimulationChunk {
            let copy = SimulationChunk(cells: COWArray(sharing: cells.readOnly),
                                       thermalStates: COWArray(sharing: thermalStates.readOnly),
                                       velocityYQ8: COWArray(sharing: velocityYQ8.readOnly),
                                       travelRemainderQ8: COWArray(sharing: travelRemainderQ8.readOnly),
                                       tileAmbients: tileAmbients)
            copy.occupiedCount = occupiedCount
            copy.actingRows = actingRows
            copy.actingCellCount = actingCellCount
            copy.dirtyRect = dirtyRect
            copy.lastTouchedTick = lastTouchedTick
            copy.movedStamp = movedStamp
            copy.dirtyGeneration = dirtyGeneration
            copy.phasedWritableTick = phasedWritableTick
            copy.heatExchangeWritableTick = heatExchangeWritableTick
            copy.warmTileRows = warmTileRows
            return copy
        }

        /// Frees the spare buffers of a chunk that sleeps at the end of
        /// `tick`. A chunk the phased pass of that tick held writable keeps
        /// them: asleep beside an awake neighbour, it is still copied every
        /// tick, and without spares each copy would allocate. A chunk that
        /// exchanges heat keeps them until its tiles have all had another turn.
        func releaseArraySpares(unlessWritableAt tick: UInt64) {
            guard phasedWritableTick != tick else { return }
            guard heatExchangeWritableTick == 0
                || tick >= heatExchangeWritableTick + UInt64(ThermalExchangeRules.ticksPerTurn) else { return }
            cells.releaseSpares()
            thermalStates.releaseSpares()
            velocityYQ8.releaseSpares()
            travelRemainderQ8.releaseSpares()
        }
    }

    /// One cell's stored per-cell data. `!=` is the did-it-change comparison of
    /// every cell write: every future per-cell field must be added here.
    struct StoredCell: Equatable {
        let material: Material
        let thermal: ThermalCellState
        let velocityYQ8: Int32
        let travelRemainderQ8: Int32
    }

    /// Axis-aligned rectangle of dirty cells within a chunk, in local coordinates.
    /// All ranges are inclusive and clamped to [0, chunkWidth - 1].
    struct ChunkRect: Equatable {
        var minX: Int, maxX: Int, minY: Int, maxY: Int
    }
    public static let chunkWidth = SimulationGrid.chunkSize
    public static let coordinateBounds = -SimulationGrid.coordinateLimit...SimulationGrid.coordinateLimit
    /// Maximum number of spell commands applied per tick. Spell commands (isSpellCommand=true) take precedence over paint commands.
    public static let maxSpellCommandsPerTick: Int = 148

    /// The world rectangle defining the bounded array region.
    /// Chunks within this rect are stored in a flat array; chunks outside use overflowChunks.
    /// Default is a 16×16 chunk region (256 slots) centered at origin, matching the
    /// 1024×1024 world generation clamp.
    public let worldRect: ChunkRegion

    /// How `advance` runs the material pass. Not part of snapshots, digests or
    /// saves; restoring paths keep the schedule of the session they restore into.
    public private(set) var schedule: SimulationSchedule

    private let seed: UInt64
    private var tick: UInt64 = 0
    /// Current simulation tick (read-only).
    public var currentTick: UInt64 { tick }
    /// Times this value replaced chunk storage (with its snapshot cache) that
    /// it shared with a copy; a value that is never copied keeps it at 0. A
    /// diagnostic: not saved, digested or compared.
    public private(set) var storageCopyCount: UInt64 = 0
    private var randomState: UInt64
    /// Flat array of chunks within worldRect. Index: slot = (chunk.y - y.lowerBound) * width + (chunk.x - x.lowerBound).
    /// nil = no chunk allocated. Chunk is deallocated (set to nil) when occupiedCount reaches 0.
    private var chunks: [SimulationChunk?] {
        _read { yield chunkTable.slots }
        _modify {
            makeChunkStorageUnique()
            yield &chunkTable.slots
        }
    }
    /// Overflow dictionary for chunks outside worldRect. Cold path; preserves ±1,000,000 coordinate contract.
    private var overflowChunks: [ChunkPosition: SimulationChunk] {
        _read { yield chunkTable.overflow }
        _modify {
            makeChunkStorageUnique()
            yield &chunkTable.overflow
        }
    }
    /// Storage behind `chunks` and `overflowChunks`. A reference, so the tick's
    /// cell readers can hold it and see chunks allocated mid-pass. Copies of a
    /// `Simulation` share it copy-on-write: `makeChunkStorageUnique()` gives a
    /// value its own table of independent chunks before its first write.
    private final class ChunkTable {
        // Unchecked: the tick reads these per cell, where the runtime
        // exclusivity check costs 10-28% of a single-threaded tick.
        @exclusivity(unchecked) var slots: [SimulationChunk?]
        @exclusivity(unchecked) var overflow: [ChunkPosition: SimulationChunk]

        init(slots: [SimulationChunk?], overflow: [ChunkPosition: SimulationChunk] = [:]) {
            self.slots = slots
            self.overflow = overflow
        }
    }
    private var chunkTable: ChunkTable
    /// Slots of `chunks` that hold a chunk. Every per-tick and per-snapshot
    /// loop iterates this index instead of the whole table, so their cost
    /// follows the allocated chunks, not the area of `worldRect`.
    private var allocatedSlots: Set<Int> = []
    /// Residency of a residency-gated (streamed-world) simulation; nil when ungated.
    private var streamedResidency: StreamedResidency? = nil
    /// True while the material pass runs; writes outside it are external.
    private var isRunningMaterialPass = false
    /// Mean displacement of the liquid cells that moved in each chunk during the
    /// last completed tick, credited to the destination cell's chunk. A chunk
    /// without a liquid move has no entry. Cleared at the start of every
    /// completed `advance()`; restored state keeps its flows until then.
    public private(set) var chunkFlows: [ChunkPosition: FlowVelocity] = [:]
    /// `chunkFlows` sorted by (chunkY, chunkX), the order the snapshot publishes.
    private var sortedChunkFlows: [ChunkFlowVelocity] = []
    /// The running material pass's liquid moves; empty between ticks.
    private var flowRecorder: ChunkFlowRecorder
    /// Phase changes the material and heat exchange passes applied since this value was built; a
    /// loaded save starts at zero. The same at every worker count. A diagnostic:
    /// no rule reads it, and it is in no digest, snapshot or save.
    public private(set) var phaseChangeCounts = PhaseChangeCounts()
    /// Work of the heat exchange pass since this value was built; a loaded save
    /// starts at zero. A diagnostic like `phaseChangeCounts`.
    public private(set) var thermalExchangeCounts = ThermalExchangeCounts()
    private var commands: [UInt64: [SimulationCommand]] = [:]
    /// True only during `advance()`. When true, `set()` stamps `lastTouchedTick = tick &+ 1`
    /// so the end-of-tick sleep check can test `lastTouchedTick == tick`.
    private var isAdvancing: Bool = false
    /// Set of chunk positions whose stored per-cell data changed this tick.
    /// Cell writes publish only on a `StoredCell` change (`publishIfChanged`, or
    /// `mergePhasedWorkers` for the material pass); `installResidentChunk`,
    /// `deallocateChunk` and `commitPhasedTable`'s provisional chunks publish too.
    /// Waking (`wakeChunk`/`wakeEdgeNeighbour`) never publishes.
    /// Cleared by `takeDirtyChunks()` or at the start of the next tick (`advance()`).
    private var dirtyChunks: Set<ChunkPosition> = []
    /// Bumped whenever `dirtyChunks` is cleared, so `SimulationChunk.dirtyGeneration`
    /// can prove membership without hashing on every cell write.
    private var dirtyGeneration: UInt64 = 1

    /// Set of chunk positions deallocated this tick (occupiedCount reached 0).
    /// Populated by `deallocateChunk(at:)`. Cleared by `takeRemovedChunks()` or at the
    /// start of the next tick (`advance()`).
    private var removedChunksThisTick: Set<ChunkPosition> = []
    /// The chunk part of the last built snapshot, kept so the next build
    /// publishes the same table and key set again instead of rebuilding them.
    ///
    /// Up to three chunk tables: `current`, which the last build published,
    /// and two spares that earlier builds published. A build writes only a
    /// table no snapshot references (`isKnownUniquelyReferenced`), so a
    /// published snapshot never changes. While a host holds the last two
    /// snapshots, the build writes the spare their predecessor released
    /// instead of copying the held table. `advance` empties the free spares
    /// before it writes any cell, so a spare never keeps chunk buffers alive
    /// that the live chunks could write again.
    ///
    /// A class box, so the non-mutating `snapshot` getter can update it.
    /// Unmutated copies of a `Simulation` share the box until the first advance
    /// or cell write of one of them, which gives that value an empty box
    /// (`makeChunkStorageUnique()`). Any of the unmutated copies may refresh a
    /// shared box, so it stores no tick or stamp: every build checks the table
    /// it writes against the live chunks and takes each entry from live chunk
    /// storage, which leaves the cache correct for every copy. A value and its
    /// unmutated copies must stay on one thread or isolation domain (a save
    /// encodes a copy on the thread that owns the value).
    private final class SnapshotCache {
        /// The last built snapshot's chunks by position; its keys are `keys`.
        var current = SnapshotChunkTable()
        /// The table `current` replaced last; nil until a build replaces one.
        var spareNewer: SnapshotChunkTable?
        /// The table `spareNewer` held before; nil until a second replacement.
        var spareOlder: SnapshotChunkTable?
        /// `keys` in (chunkY, chunkX) order.
        var sortedPositions: [ChunkPosition] = []
        /// Positions of the live chunks when the cache was last refreshed.
        var keys: Set<ChunkPosition> = []

        /// Makes a table no snapshot references `current` and returns it,
        /// keeping the shared `current` as the newer spare. Takes the older
        /// spare, else the newer one, when nothing else references it; when
        /// every table is held, makes a new one that holds `current`'s entries
        /// (whose first write copies them once) or, when the live count
        /// differs, empty storage sized for the live chunks. Call only while
        /// `current` is shared.
        func takeWritableSpare() -> SnapshotChunkTable {
            let previous = current
            let taken: SnapshotChunkTable
            if isKnownUniquelyReferenced(&spareOlder), let spare = spareOlder {
                taken = spare
                spareOlder = spareNewer
            } else if isKnownUniquelyReferenced(&spareNewer), let spare = spareNewer {
                taken = spare
            } else {
                spareOlder = spareNewer
                taken = SnapshotChunkTable(entries: previous.entries.count == sortedPositions.count
                    ? previous.entries : Dictionary(minimumCapacity: sortedPositions.count))
            }
            spareNewer = previous
            current = taken
            return taken
        }

        /// Empties each spare that nothing else references, keeping its
        /// capacity. Never touches `current`.
        func clearFreeSpares() {
            if isKnownUniquelyReferenced(&spareNewer) { spareNewer?.clearKeepingCapacity() }
            if isKnownUniquelyReferenced(&spareOlder) { spareOlder?.clearKeepingCapacity() }
        }
    }
    private var snapshotAssemblyCache = SnapshotCache()

    /// A live active chunk with work at tick start, and the state the phased
    /// material pass captures for it.
    private typealias PhasedSource = (position: ChunkPosition, chunk: SimulationChunk,
                                      isActing: Bool, dirtyRect: ChunkRect?)

    /// Reusable state of the phased material pass: the chunk table with its
    /// recycle pool, one worker per worker index, the unit cursor, the pass
    /// buffers, and the diagnostics of the last phased tick. A class box so
    /// `Simulation` stays a value; `advance` replaces it when a copy of this
    /// simulation shares it.
    private final class PhasedScratch {
        let table = PhasedChunkTable()
        let workers: [PhasedWorker]
        let cursor = PhasedWorker.UnitCursor()
        var diagnostics = PhasedChunkTable.Diagnostics()
        // Buffers of the pass, empty between ticks. The owner thread takes one
        // out, uses it as a local and puts it back emptied with its capacity.
        var sources: [PhasedSource] = []
        /// Position of each source.
        var sourcePositions: [ChunkPosition] = []
        /// Table entry of each source.
        var sourceEntries: [Int] = []
        /// Threads that processed a unit this tick.
        var threads: Set<UInt64> = []
        /// Entries the workers touched in the current phase.
        var touched: [Int] = []

        init(workerCount: Int) {
            workers = (0..<workerCount).map { _ in PhasedWorker() }
        }
    }
    private var phasedScratch: PhasedScratch?
    /// Reused buffers of the heat exchange pass; replaced when a copy of this
    /// simulation shares them.
    private var thermalExchangeTable: ThermalExchangeTable?
    /// Where the world takes its ambient temperature from. Not saved and not in
    /// the digest: the owner sets it from the level or the generator, and loading
    /// a save keeps it. Setting it takes the new values into every chunk.
    var ambientField = AmbientField.uniform(0) {
        didSet { refreshTileAmbients() }
    }
    /// Test-only: false closes the world off, so no cell gives heat to its
    /// surroundings or takes any from them.
    var exchangesWithAmbient = true
    /// Test-only: records the largest reach of every phased cell access in
    /// `phasedDiagnostics.maxObservedReach`.
    var auditsPhasedReach = false
    /// Counters of the last phased tick; empty before the first one.
    var phasedDiagnostics: PhasedChunkTable.Diagnostics {
        phasedScratch?.diagnostics ?? PhasedChunkTable.Diagnostics()
    }
    /// Test hook: capacity of each phased worker's contact buffer; empty before
    /// the first phased tick.
    var phasedContactCapacities: [Int] {
        phasedScratch?.workers.map(\.contacts.capacity) ?? []
    }
    /// Test hook: capacities of each phased worker's two splash buffers; empty
    /// before the first phased tick.
    var phasedSplashCapacities: [Int] {
        phasedScratch?.workers.flatMap { [$0.splashCandidates.capacity, $0.inPlaceStops.capacity] } ?? []
    }

    /// Pending explosions queued from material behaviors, processed FIFO after the material pass.
    var pendingExplosions: [ExplosionInput] = []
    /// Every explosion of the completed tick, in order: the painted blast, then the queued and
    /// chained explosions, then projectile blasts. The one list CaveRun and StreamedCreatures read
    /// for creature and player damage; each clears it after use.
    var explosionDamageEvents: [ExplosionDamageEvent] = []
    /// Presentation-only blast flash cells from the completed tick; excluded from digest.
    var lastBlastFlash: BlastFlash = BlastFlash(cells: [], tick: 0)
    /// Head cursor for O(1) FIFO drain of pendingExplosions. Advanced by drainPendingExplosions;
    /// reset to 0 in material phase; cleared in projectile phase after drain.
    private var explosionQueueHead: Int = 0
    /// Projectile paths recorded during the projectile pass.
    /// Reset each tick; session-only data for creature and player hit detection.
    var lastProjectilePaths: [(projectileId: UInt64, cells: [CellPosition], damageType: DamageType, damageBonus: Int, owner: ProjectileOwner)] = []
    /// Optional audio playback delegate. Nil by default; set by the host to receive
    /// presentation-only audio events during the tick. Must be non-blocking.
    public var audioPlayback: AudioPlayback? = nil
    /// Optional observer of pass boundaries, for a host that measures a tick.
    /// Nil by default. A call says that the pass has just ended: all time since
    /// the previous call, or since `advance` began, belongs to it. A pass may
    /// be reported several times per tick; its parts add up.
    ///
    /// Called synchronously on the thread that runs `advance`, never on a
    /// material worker. It must not touch the simulation and cannot throw. Not
    /// saved, digested or published. A value copy shares the closure; a
    /// restored simulation has none, and neither does the simulation a cave run
    /// starts on sanctuary entry (as with `audioPlayback`).
    public var tickPassHook: ((TickPass) -> Void)? = nil
    /// Material-contact candidates of the running material pass (the phases
    /// folded so far), in rank order; empty between ticks. Reserved to
    /// `MaterialContact.eventCap` on the first reset. Not saved, digested or
    /// published.
    var contactCandidates: [ContactCandidate] = []
    /// Splashes of the running material pass whose liquid is still to be checked
    /// (`offerSupportedSplashes`), and the cells where a faller stopped without
    /// moving. Empty between ticks, never allocated without a sink. Not saved,
    /// digested or published.
    var splashCandidates: [SplashCandidate] = []
    var inPlaceStops: Set<CellPosition> = []
    /// Tick of the last played burning event per bucket. Reserved to
    /// `MaterialContact.fireCadenceCapacity` on the first reset with a sink. Not
    /// saved, digested or published.
    var fireCadence: [ContactBucket: UInt64] = [:]
    /// Scratch for the in-place cadence prune: the expired buckets, removed after
    /// the scan. Empty between ticks; reserved with `fireCadence`. Not saved,
    /// digested or published.
    var expiredFireBuckets: [ContactBucket] = []

    /// Tick of the last played flask collect / pour sound. Not saved, digested or published.
    var lastFlaskCollectAudioTick: UInt64? = nil
    var lastFlaskPourAudioTick: UInt64? = nil
    static let flaskAudioIntervalTicks: UInt64 = 6
    /// The player's body, set by Cave Run and StreamedRun before each
    /// tick's projectile pass. A shot with an owner (player or creature) passes
    /// through it unless it has friendlyFire; a world shot does not.
    /// CreatureTick.advance tests creature-owned paths against it for
    /// player damage. Nil means no pass-through and no player hits.
    public var ownerBody: CellRect? = nil
    /// Active projectiles in the simulation. Advanced after material/explosion pass each tick.
    /// Readable inside the module for session-only entity state the snapshot omits.
    private(set) var projectiles: [ProjectileEntity] = []
    /// Monotonically increasing ID for new projectiles.
    private var nextProjectileId: UInt64 = 1
    /// Live debris particles, flying or waiting, in ascending id order.
    /// Advanced after projectiles each tick.
    private var debris: [DebrisParticle] = []
    /// Monotonically increasing ID for new debris particles.
    private var nextDebrisId: UInt64 = 1
    /// Material throws the next tick applies, in that order.
    private var queuedThrows: [MaterialThrow] = []
    /// Active rigid bodies in the simulation. Advanced after debris each tick.
    /// Not saved (transient session state).
    var rigidBodies: [RigidBodyEntity] = []
    /// Monotonically increasing ID for new rigid bodies.
    private var nextRigidBodyId: UInt64 = 1
    /// Entity commands queued by tick (spawn, remove, applyImpulse).
    /// Applied in command phase after material commands, before material pass.
    var entityCommands: [UInt64: [RigidBodyCommand]] = [:]
    /// Brush work queued by tick, applied once. Not digested or replayed, and
    /// outside the spell command budget; NRSW saves the next tick's brush work.
    var paintStrokes: [UInt64: [PaintStroke]] = [:]
    /// At most one painted blast per tick.
    var paintedBlasts: [UInt64: ExplosionInput] = [:]

    /// Creates a new simulation with the given seed and world rectangle.
    /// - Parameters:
    ///   - seed: The world seed for deterministic generation and RNG.
    ///   - worldRect: The bounded chunk region stored in a flat array. Default is
    ///     a 16×16 region (256 slots) centered at origin, covering all verified
    ///     world sizes (max 1024×512, origin at (-w/2, -h/2) → chunks x:-8..7, y:-4..3).
    ///     Chunks outside this rect use a cold-path overflow dictionary preserving the
    ///     ±1,000,000 coordinate contract.
    ///   - schedule: How `advance` runs the material pass. Default `.singleWorker`.
    public init(seed: UInt64, worldRect: ChunkRegion = ChunkRegion(x: -8...7, y: -8...7),
                schedule: SimulationSchedule = .singleWorker) {
        self.seed = seed
        self.randomState = seed
        self.worldRect = worldRect
        self.schedule = schedule
        self.chunkTable = ChunkTable(slots: [SimulationChunk?](repeating: nil, count: worldRect.chunkCount))
        self.flowRecorder = ChunkFlowRecorder(worldRect: worldRect)
    }

    /// Gives this value its own chunk storage and an empty snapshot cache
    /// before a write when a copy shares them: a new table of independent
    /// chunks, so neither the occupied slots nor the cell contents stay shared.
    /// `advance()` calls it once up front and then writes in place, because
    /// its readers hold the table. A shared table implies a shared cache box:
    /// only a value copy shares them, and it shares both.
    private mutating func makeChunkStorageUnique() {
        guard !isAdvancing, !isKnownUniquelyReferenced(&chunkTable) else { return }
        replaceChunkStorage()
        storageCopyCount &+= 1
    }

    /// Gives this value storage no other copy can reach, so it may move to
    /// another thread than the value it was copied from: its own chunks, an
    /// empty snapshot cache and no phased scratch (the next phased tick makes
    /// one, and `phasedDiagnostics` is empty until then). The cell buffers stay
    /// shared until a write, which copies a buffer another value still holds.
    /// Not counted in `storageCopyCount`, which counts copies a write forced.
    /// Call between ticks.
    mutating func detachStorage() {
        replaceChunkStorage()
        phasedScratch = nil
    }

    /// Swaps in a new table of independent chunks and an empty snapshot cache.
    /// The new box is empty, not a copy, because a copied box would share its
    /// `SnapshotChunkTable` objects; the next build fills it from the live chunks.
    private mutating func replaceChunkStorage() {
        chunkTable = ChunkTable(slots: chunkTable.slots.map { $0?.independentCopy() },
                                overflow: chunkTable.overflow.mapValues { $0.independentCopy() })
        snapshotAssemblyCache = SnapshotCache()
    }

    /// Returns the flat-array slot index for `chunk` when inside `worldRect`,
    /// or nil if the chunk is outside the rect (belongs in overflow).
    private func slot(for chunk: ChunkPosition) -> Int? {
        guard worldRect.contains(chunk) else { return nil }
        return (chunk.y - worldRect.y.lowerBound) * worldRect.width + (chunk.x - worldRect.x.lowerBound)
    }

    /// Returns the chunk at `position` from the flat array (in-rect) or overflow dict.
    private func chunk(at position: ChunkPosition) -> SimulationChunk? {
        if let slot = slot(for: position) { return chunks[slot] }
        return overflowChunks[position]
    }

    /// Test-only: a weak view of the live chunk's buffers at `position`.
    /// Never creates a chunk and never touches uniqueness (weak references only).
    /// Returns nil when no live chunk exists at `position` (never allocated,
    /// deallocated, evicted, or outside the world).
    internal func chunkBuffersForTesting(at position: ChunkPosition) -> ChunkBuffersForTesting? {
        guard let live = chunk(at: position) else { return nil }
        func weakly(_ spares: [AnyObject]) -> [WeakObjectReference] {
            spares.map { WeakObjectReference(object: $0) }
        }
        let cellsSpares = weakly(live.cells.spareBuffersForTesting)
        return ChunkBuffersForTesting(
            liveCellsIdentity: live.cells.bufferIdentity,
            cellsSpares: cellsSpares,
            allSpares: cellsSpares + weakly(live.thermalStates.spareBuffersForTesting)
                + weakly(live.velocityYQ8.spareBuffersForTesting)
                + weakly(live.travelRemainderQ8.spareBuffersForTesting),
            isAwake: live.dirtyRect != nil)
    }

    internal struct ChunkBuffersForTesting {
        /// Identity of the live `cells` buffer.
        let liveCellsIdentity: ObjectIdentifier
        /// Spare buffers of `cells`, newer first (0...2 entries).
        let cellsSpares: [WeakObjectReference]
        /// Spare buffers of all four arrays (0...8 entries).
        let allSpares: [WeakObjectReference]
        /// True while the chunk is awake (`dirtyRect != nil`).
        let isAwake: Bool
    }

    internal struct WeakObjectReference { weak var object: AnyObject? }

    /// Returns the mutable chunk at `position`, creating it lazily when `create`
    /// is true. Never allocates when `create` is false. Outside a tick it first
    /// separates storage a copy shares, so the caller writes this value's chunk.
    private mutating func chunkMutating(at position: ChunkPosition, create: Bool) -> SimulationChunk? {
        if !isAdvancing { makeChunkStorageUnique() }
        if let slot = slot(for: position) {
            if let existing = chunks[slot] { return existing }
            guard create, admitsAllocation(at: position) else { return nil }
            let newChunk = SimulationChunk(tileAmbients: ambientField.tileAmbients(of: position))
            chunks[slot] = newChunk
            allocatedSlots.insert(slot)
            return newChunk
        } else {
            if let existing = overflowChunks[position] { return existing }
            guard create, admitsAllocation(at: position) else { return nil }
            let newChunk = SimulationChunk(tileAmbients: ambientField.tileAmbients(of: position))
            overflowChunks[position] = newChunk
            return newChunk
        }
    }

    /// Deallocates (sets to nil / removes from overflow) the chunk at `position`
    /// when its occupiedCount reaches 0. Marks the chunk dirty so the publisher
    /// sees it as removed this tick.
    private mutating func deallocateChunk(at position: ChunkPosition) {
        if let slot = slot(for: position) {
            chunks[slot] = nil
            allocatedSlots.remove(slot)
        } else {
            overflowChunks.removeValue(forKey: position)
        }
        dirtyChunks.insert(position)
        removedChunksThisTick.insert(position)
    }

    /// Internal restoring initializer for save decoding.
    init(seed: UInt64, tick: UInt64, randomState: UInt64, worldRect: ChunkRegion,
         chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState])],
         commands: [UInt64: [SimulationCommand]], schedule: SimulationSchedule = .singleWorker,
         chunkFlows: [ChunkPosition: FlowVelocity] = [:]) {
        let restoredChunks = chunks.mapValues { entry in
            (
                cells: entry.cells,
                thermalStates: entry.thermalStates,
                velocityYQ8: [Int32](repeating: 0, count: SimulationGrid.cellCount),
                travelRemainderQ8: [Int32](repeating: 0, count: SimulationGrid.cellCount)
            )
        }
        self.init(seed: seed, tick: tick, randomState: randomState,
                  worldRect: worldRect, chunksWithMotion: restoredChunks, commands: commands,
                  schedule: schedule, chunkFlows: chunkFlows)
    }

    /// Internal restoring initializer for save decoding.
    /// - Parameters:
    ///   - seed: The world seed.
    ///   - tick: The completed tick count.
    ///   - randomState: The SplitMix64 RNG state.
    ///   - worldRect: The bounded chunk region for the flat array.
    ///   - chunks: Dictionary of chunk positions to their cell and thermal arrays.
    ///   - commands: Grouped pending commands keyed by tick, already in enqueue order per tick.
    ///   - schedule: How `advance` runs the material pass; not stored in saves.
    ///   - chunkFlows: The completed tick's liquid flow field, published until the next
    ///     completed `advance()`; the decoder validates it.
    init(seed: UInt64, tick: UInt64, randomState: UInt64, worldRect: ChunkRegion,
         chunksWithMotion: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState],
                                            velocityYQ8: [Int32], travelRemainderQ8: [Int32])],
         commands: [UInt64: [SimulationCommand]], schedule: SimulationSchedule = .singleWorker,
         chunkFlows: [ChunkPosition: FlowVelocity] = [:]) {
        self.seed = seed
        self.tick = tick
        self.randomState = randomState
        self.worldRect = worldRect
        self.schedule = schedule
        self.chunkTable = ChunkTable(slots: [SimulationChunk?](repeating: nil, count: worldRect.chunkCount))
        self.flowRecorder = ChunkFlowRecorder(worldRect: worldRect)
        self.commands = commands
        restoreChunkFlows(chunkFlows)

        for (position, (cells, thermalStates, velocityYQ8, travelRemainderQ8)) in chunksWithMotion {
            // Decoder guarantees cells/thermalStates are exactly SimulationGrid.cellCount
            // by validating cellCount <= 4096 per chunk and materializing fixed-size arrays.
            let chunk = SimulationChunk(tileAmbients: ambientField.tileAmbients(of: position))
            var occupied = 0
            var acting = 0
            for (index, material) in cells.enumerated() where material != .empty {
                chunk.cells.write { $0[index] = material }
                chunk.thermalStates.write { $0[index] = thermalStates[index] }
                chunk.warmTileRows.note(thermalStates[index], atIndex: index, ambients: chunk.tileAmbients)
                chunk.velocityYQ8.write { $0[index] = velocityYQ8[index] }
                chunk.travelRemainderQ8.write { $0[index] = travelRemainderQ8[index] }
                occupied += 1
                if MaterialBehavior.acts(for: material) {
                    acting += 1
                    chunk.actingRows[index / Self.chunkWidth] |= UInt64(1) << UInt64(index % Self.chunkWidth)
                }
            }
            chunk.occupiedCount = occupied
            chunk.actingCellCount = acting
            if occupied > 0 {
                // Restored chunks must be awake to simulate — mark the full chunk dirty
                // and track acting cells so sleep eligibility is correct.
                chunk.dirtyRect = ChunkRect(minX: 0, maxX: Self.chunkWidth - 1,
                                            minY: 0, maxY: Self.chunkWidth - 1)
                if let slot = slot(for: position) {
                    self.chunks[slot] = chunk
                    allocatedSlots.insert(slot)
                } else {
                    overflowChunks[position] = chunk
                }
            }
        }
    }

    /// Internal accessor returning all pending commands in (tick, enqueue order) order.
    var pendingCommands: [SimulationCommand] {
        commands.keys.sorted().flatMap { tick in
            commands[tick] ?? []
        }
    }

    /// Replaces the published flow field with restored state.
    mutating func restoreChunkFlows(_ flows: [ChunkPosition: FlowVelocity]) {
        publishChunkFlows(flows.map { ChunkFlowVelocity(position: $0.key, velocity: $0.value) }
            .sorted { ($0.position.y, $0.position.x) < ($1.position.y, $1.position.x) })
    }

    /// The one writer of `chunkFlows` and `sortedChunkFlows`; `sorted` is in
    /// (chunkY, chunkX) order with one entry per chunk.
    private mutating func publishChunkFlows(_ sorted: [ChunkFlowVelocity]) {
        guard !sorted.isEmpty || !sortedChunkFlows.isEmpty else { return }
        sortedChunkFlows = sorted
        chunkFlows = Dictionary(uniqueKeysWithValues: sorted.map { ($0.position, $0.velocity) })
    }

    public var snapshot: SimulationSnapshot {
        // Read dirty set without clearing (drained at next advance() start or by future incremental publisher)
        let dirtySet = dirtyChunks
        let cache = snapshotAssemblyCache

        if !liveSetMatchesCache() {
            refreshLiveSetCache()
        }
        assertCacheKeysMatchLiveSet()

        // Every entry comes fresh from its live chunk, sharing the chunk's
        // buffers, and is stored only when its buffers differ from the
        // table's. A table no snapshot references is written in place. A held
        // table that matches the live chunks is published again; otherwise
        // the build writes a spare (see `SnapshotCache`). The uniqueness
        // check reads `cache.current` in place: a local reference to it would
        // make it look shared.
        let table: SnapshotChunkTable
        if isKnownUniquelyReferenced(&cache.current) {
            cache.current.update(cache.sortedPositions) { liveSnapshotEntry(at: $0) }
            table = cache.current
        } else if cache.current.matches(cache.sortedPositions, liveEntry: { liveSnapshotEntry(at: $0) }) {
            table = cache.current
        } else {
            table = cache.takeWritableSpare()
            table.update(cache.sortedPositions) { liveSnapshotEntry(at: $0) }
        }
        assertTableMatchesLiveSet(table)

        // Build dirty array from dirtySet positions, in canonical order, using the table's entries
        let entries = table.entries
        var dirty: [ChunkSnapshot] = []
        dirty.reserveCapacity(dirtySet.count)
        for pos in cache.sortedPositions where dirtySet.contains(pos) {
            if let snap = entries[pos] { dirty.append(snap) }
        }

        // Return SimulationSnapshot with IncrementalChunks
        return SimulationSnapshot(
            tick: tick,
            seed: seed,
            randomState: randomState,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: dirty,
                fullKeys: cache.keys,
                allCount: entries.count,
                table: table
            ),
            blastFlash: lastBlastFlash,
            projectiles: projectiles.map { $0.snapshot() },
            debris: debris.map { $0.snapshot() },
            rigidBodies: rigidBodies.map { RigidBodySnapshot(from: $0) },
            chunkFlows: sortedChunkFlows,
            ambientField: ambientField
        )
    }

    /// Returns the set of chunks dirtied this tick and clears the internal set.
    /// Must be called from the same thread that runs `advance()` (the simulation worker thread).
    public mutating func takeDirtyChunks() -> Set<ChunkPosition> {
        let result = dirtyChunks
        dirtyChunks.removeAll()
        dirtyGeneration &+= 1
        return result
    }

    /// Returns the set of chunks deallocated this tick and clears the internal set.
    /// Must be called from the same thread that runs `advance()` (the simulation worker thread).
    public mutating func takeRemovedChunks() -> Set<ChunkPosition> {
        let result = removedChunksThisTick
        removedChunksThisTick.removeAll()
        return result
    }

    /// Size of the raw dirty set of the current tick, for tests via `@testable import`.
    /// Counts every position marked dirty, including chunks deallocated this tick,
    /// whereas `incrementalSnapshot.dirty` keeps only live positions.
    internal var dirtyChunkCount: Int { dirtyChunks.count }

    /// Builds an `IncrementalSnapshot` from the current `dirtyChunks` and `removedChunksThisTick`
    /// sets without draining them (that's the job of `takeDirtyChunks()` / `takeRemovedChunks()`).
    ///
    /// Never changes the snapshot cache, so it may run before or after `snapshot`, or alone.
    /// The full snapshot and incremental snapshots share underlying cell/thermal storage via
    /// Swift's built-in array copy-on-write; no manual reuse logic is required.
    ///
    /// `removed` excludes chunks that were deallocated and re-created in the same tick — those
    /// land only in `dirty`. `dirty` is sorted by (chunkY, chunkX) for deterministic replay.
    /// `allKeys` is the full validity set of all active chunk positions (in-rect + overflow),
    /// the cached key set when it matches the live chunks.
    public var incrementalSnapshot: IncrementalSnapshot {
        let dirtySet = dirtyChunks

        // Only truly-removed chunks (still not live) belong in `removed`.
        let removed = removedChunksThisTick.filter { chunk(at: $0) == nil }

        // Sort dirty positions canonically; skip positions whose chunk is no longer live.
        let sortedDirty = dirtySet
            .filter { chunk(at: $0) != nil }
            .sorted { $0.y < $1.y || ($0.y == $1.y && $0.x < $1.x) }

        // Fresh `ChunkSnapshot` values are created for each dirty chunk; Swift array COW shares
        // the underlying buffers with the full snapshot's chunks when `snapshot` was called first.
        var dirtySnapshots: [ChunkSnapshot] = []
        dirtySnapshots.reserveCapacity(sortedDirty.count)
        for pos in sortedDirty {
            guard let live = chunk(at: pos) else { continue }
            dirtySnapshots.append(ChunkSnapshot(
                position: pos,
                cells: live.cells,
                thermalStates: live.thermalStates,
                velocityYQ8: live.velocityYQ8,
                travelRemainderQ8: live.travelRemainderQ8
            ))
        }

        // allKeys = all live chunk positions (in-rect + overflow).
        if liveSetMatchesCache() {
            assertCacheKeysMatchLiveSet()
            return IncrementalSnapshot(dirty: dirtySnapshots, removed: removed, allKeys: snapshotAssemblyCache.keys)
        }
        var allKeys: Set<ChunkPosition> = []
        allKeys.reserveCapacity(allocatedSlots.count + overflowChunks.count)
        for slot in allocatedSlots {
            allKeys.insert(position(ofSlot: slot))
        }
        for pos in overflowChunks.keys {
            allKeys.insert(pos)
        }

        return IncrementalSnapshot(dirty: dirtySnapshots, removed: removed, allKeys: allKeys)
    }

    /// The chunk position of in-rect `slot`.
    private func position(ofSlot slot: Int) -> ChunkPosition {
        ChunkPosition(x: worldRect.x.lowerBound + slot % worldRect.width,
                      y: worldRect.y.lowerBound + slot / worldRect.width)
    }

    /// True when the snapshot cache's key set is exactly the set of live
    /// chunk positions (in-rect + overflow). Allocates nothing.
    private func liveSetMatchesCache() -> Bool {
        let keys = snapshotAssemblyCache.keys
        guard allocatedSlots.count + overflowChunks.count == keys.count else { return false }
        for slot in allocatedSlots where !keys.contains(position(ofSlot: slot)) {
            return false
        }
        for pos in overflowChunks.keys where !keys.contains(pos) {
            return false
        }
        return true
    }

    /// Makes the snapshot cache's positions and keys the live chunk positions
    /// and, when no snapshot references the current table, drops its entries
    /// of chunks no longer live. `sortedPositions` still lists the table's
    /// keys here, so the stale entries are found without an intermediate
    /// collection. A shared table is left alone; the build writes another.
    private func refreshLiveSetCache() {
        let cache = snapshotAssemblyCache
        if isKnownUniquelyReferenced(&cache.current) {
            cache.current.removeEntries(at: cache.sortedPositions) { chunk(at: $0) == nil }
        }
        cache.sortedPositions.removeAll(keepingCapacity: true)
        cache.sortedPositions.reserveCapacity(allocatedSlots.count + overflowChunks.count)
        for slot in allocatedSlots {
            cache.sortedPositions.append(position(ofSlot: slot))
        }
        for pos in overflowChunks.keys {
            cache.sortedPositions.append(pos)
        }
        // Sort by ChunkPosition for deterministic digest
        cache.sortedPositions.sort { ordered($0, $1) }
        cache.keys = Set(cache.sortedPositions)
    }

    /// Debug builds: the cached key set equals the live chunk positions.
    private func assertCacheKeysMatchLiveSet() {
        #if DEBUG
        var live = Set(allocatedSlots.map { position(ofSlot: $0) })
        live.formUnion(overflowChunks.keys)
        assert(snapshotAssemblyCache.keys == live, "snapshot cache keys differ from the live chunks")
        #endif
    }

    /// Debug builds: `table` holds one entry per cached key, and each shares
    /// its buffers with the live chunk there.
    private func assertTableMatchesLiveSet(_ table: SnapshotChunkTable) {
        #if DEBUG
        let cache = snapshotAssemblyCache
        assert(table.entries.count == cache.keys.count, "snapshot table count differs from the live chunks")
        for pos in cache.sortedPositions {
            guard let stored = table.entries[pos], let live = liveSnapshotEntry(at: pos) else {
                assertionFailure("snapshot table lacks the live chunk at \(pos)")
                continue
            }
            assert(stored.sharesStorage(with: live), "snapshot table entry at \(pos) is stale")
        }
        #endif
    }

    /// The live chunk at `position` as a snapshot entry sharing its buffers,
    /// or nil when no chunk is live there.
    private func liveSnapshotEntry(at position: ChunkPosition) -> ChunkSnapshot? {
        guard let liveChunk = chunk(at: position) else { return nil }
        return ChunkSnapshot(
            position: position,
            cells: liveChunk.cells,
            thermalStates: liveChunk.thermalStates,
            velocityYQ8: liveChunk.velocityYQ8,
            travelRemainderQ8: liveChunk.travelRemainderQ8
        )
    }

    /// Test-only: identities of the snapshot cache's current table and of its
    /// spares (newer first), with each spare's entry count. Keeps no reference.
    internal var snapshotTableIdentitiesForTesting: (current: ObjectIdentifier, spares: [ObjectIdentifier],
                                                    spareEntryCounts: [Int]) {
        let cache = snapshotAssemblyCache
        let spares = [cache.spareNewer, cache.spareOlder].compactMap { $0 }
        return (ObjectIdentifier(cache.current), spares.map { ObjectIdentifier($0) }, spares.map { $0.entries.count })
    }

    // MARK: - Save / load (Cave Run v3)

    /// Encodes this simulation's current state to the Cave Run v3 save format,
    /// which carries no debris (tests only; run saves carry it).
    /// - Parameters:
    ///   - digest: The header digest (typically `snapshot.digest`) to embed so
    ///     decoders can verify material-state integrity.
    ///   - character: The persisted character state (position, grounded,
    ///     verticalVelocity, verticalRemainder).
    /// - Returns: Full file bytes (24-byte NRSV header + v3 payload).
    /// - Throws: `SaveError` for size-limit violations (oversized chunks,
    ///   cell entries, commands, or payload).
    public func encodedCaveRun(
        digest: UInt64,
        characterPosition: CellPosition,
        characterGrounded: Bool,
        characterVerticalVelocity: Int,
        characterVerticalRemainder: Int
    ) throws -> [UInt8] {
        guard streamedResidency == nil else { throw StreamedWorldError.unsupportedForStreamedWorld }
        return try SaveCodec().encodeCaveRun(
            seed: seed,
            tick: tick,
            randomState: randomState,
            digest: digest,
            chunks: snapshot.fullChunks,
            commands: pendingCommands,
            chunkFlows: snapshot.chunkFlows,
            characterPosition: characterPosition,
            characterGrounded: characterGrounded,
            characterVerticalVelocity: characterVerticalVelocity,
            characterVerticalRemainder: characterVerticalRemainder
        )
    }

    /// Replaces this simulation's state with the contents of a v3 Cave Run save
    /// blob, preserving enqueue order of queued commands. The blob carries no
    /// debris: the restored simulation has none and its debris ids start at 1.
    /// - Parameters:
    ///   - bytes: Full file bytes (24-byte NRSV header + v3 payload).
    ///   - expectedDigest: Optional digest to verify integrity. If provided,
    ///     throws `SaveError.digestMismatch` when the restored snapshot's
    ///     digest does not match.
    /// - Throws: `SaveError` for any format, version, size, or content
    ///   violation.
    public mutating func loadCaveRun(from bytes: [UInt8], expectedDigest: UInt64? = nil) throws {
        guard streamedResidency == nil else { throw StreamedWorldError.unsupportedForStreamedWorld }
        let decoded = try SaveCodec().decodeCaveRun(bytes)
        if let expectedDigest {
            guard decoded.storedDigest == expectedDigest else {
                throw SaveError.digestMismatch(stored: decoded.storedDigest, recomputed: expectedDigest)
            }
        }
        // Build the restored value first, verify its digest against the
        // stored digest, and only then assign `self`. A corrupt save
        // must not leave partial state behind.
        var restored = Simulation(
            seed: decoded.seed,
            tick: decoded.tick,
            randomState: decoded.randomState,
            worldRect: worldRect,
            chunks: decoded.chunks,
            commands: decoded.commands,
            schedule: schedule,
            chunkFlows: Dictionary(uniqueKeysWithValues: decoded.chunkFlows.map { ($0.position, $0.velocity) })
        )
        restored.ambientField = ambientField
        let recomputedDigest = restored.snapshot.digest
        guard recomputedDigest == decoded.storedDigest else {
            throw SaveError.digestMismatch(stored: decoded.storedDigest, recomputed: recomputedDigest)
        }
        self = restored
    }

    mutating func loadRunSaveState(_ state: RunSaveState) throws {
        guard streamedResidency == nil else { throw StreamedWorldError.unsupportedForStreamedWorld }
        var restoredChunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState],
                                              velocityYQ8: [Int32], travelRemainderQ8: [Int32])] = [:]
        restoredChunks.reserveCapacity(state.chunks.count)
        for chunk in state.chunks {
            guard restoredChunks[chunk.position] == nil else {
                throw SaveError.duplicateChunk(chunk.position)
            }
            restoredChunks[chunk.position] = (
                cells: chunk.cells,
                thermalStates: chunk.thermalStates,
                velocityYQ8: chunk.velocityYQ8,
                travelRemainderQ8: chunk.travelRemainderQ8
            )
        }

        try SaveCodec.validateDebris(state.debris)
        var restored = Simulation(
            seed: state.seed,
            tick: state.tick,
            randomState: state.randomState,
            worldRect: worldRect,
            chunksWithMotion: restoredChunks,
            commands: state.commands,
            schedule: schedule,
            chunkFlows: try SaveCodec.restorableChunkFlows(state.chunkFlows)
        )
        restored.restoreDebris(state.debris)
        restored.ambientField = ambientField
        self = restored
    }

    public mutating func enqueue(_ command: SimulationCommand) throws {
        guard command.tick > tick else {
            throw SimulationError.commandTickNotInFuture
        }
        try SimulationGrid.validate(command.position)
        commands[command.tick, default: []].append(command)
    }

    /// Spell commands queued for `tick`.
    func spellCommandCount(at tick: UInt64) -> Int {
        commands[tick]?.reduce(0) { $0 + ($1.isSpellCommand ? 1 : 0) } ?? 0
    }

    /// Takes back the newest `count` commands of `tick`; no-op when the tick
    /// already ran.
    mutating func discardNewestCommands(_ count: Int, at tick: UInt64) {
        guard count > 0, var queued = commands[tick] else { return }
        queued.removeLast(min(count, queued.count))
        commands[tick] = queued.isEmpty ? nil : queued
    }

    /// Drops every queued command, explosion and material throw: a streamed run
    /// whose player died this tick keeps no write its creature step queued.
    mutating func discardQueuedWrites() {
        commands.removeAll()
        pendingExplosions.removeAll()
        explosionQueueHead = 0
        queuedThrows.removeAll()
    }

    /// Queues `materialThrow` for the next tick, its rectangle clamped to
    /// `coordinateBounds`. Ignored when nothing of the rectangle is left or
    /// `maxQueuedMaterialThrows` are queued already. The rectangle may reach
    /// past the world or its resident chunks: cells there are never thrown.
    mutating func queueMaterialThrow(_ materialThrow: MaterialThrow) {
        precondition(materialThrow.isWithinLimits, "material throw beyond its limits: \(materialThrow)")
        let cells = materialThrow.cells
        let bounds = Self.coordinateBounds
        let clamped = CellRect(minX: max(cells.minX, bounds.lowerBound), minY: max(cells.minY, bounds.lowerBound),
                               maxX: min(cells.maxX, bounds.upperBound), maxY: min(cells.maxY, bounds.upperBound))
        guard clamped.minX <= clamped.maxX, clamped.minY <= clamped.maxY,
              queuedThrows.count < maxQueuedMaterialThrows else { return }
        queuedThrows.append(MaterialThrow(cells: clamped, impulse: materialThrow.impulse,
                                          cellLimit: materialThrow.cellLimit, matter: materialThrow.matter))
    }

    /// Writes `material` into `cells` at once, between ticks: no command budget
    /// can drop the write. Indestructible cells keep their material.
    mutating func sealCells(_ cells: [CellPosition], with material: Material) {
        for cell in cells where isInBounds(cell) {
            set(material, at: cell)
        }
    }

    public func materialForGameplay(at position: CellPosition) -> Material {
        material(at: position)
    }

    /// The chunk's flow if the cell holds a liquid, else zero.
    func liquidVelocity(at position: CellPosition) -> FlowVelocity {
        guard material(at: position).isLiquid else { return .zero }
        return chunkFlows[ChunkPosition(cell: position)] ?? .zero
    }

    /// Advances one tick, restricting physics to the optional chunk region.
    /// `characterPosition` only ranks material-contact audio; it is not stored,
    /// digested, saved or replayed.
    public mutating func advance(activeChunks: ChunkRegion? = nil, characterPosition: CellPosition? = nil) throws {
        try validateResidentActiveRegion(activeChunks)
        let (nextTick, overflow) = tick.addingReportingOverflow(1)
        guard !overflow else {
            throw SimulationError.tickOverflow
        }
        publishChunkFlows([])
        var tickCommands = commands.removeValue(forKey: nextTick) ?? []

        // Apply command budget: sort spell commands first, then truncate to maxSpellCommandsPerTick.
        // Exempt tick 1 (world initialization) from budget — all init commands must apply.
        if nextTick > 1 && tickCommands.count > Simulation.maxSpellCommandsPerTick {
            tickCommands.sort { lhs, rhs in
                if lhs.isSpellCommand != rhs.isSpellCommand {
                    return lhs.isSpellCommand // spell commands (true) come before paint commands (false)
                }
                return false // stable order within same type
            }
            tickCommands = Array(tickCommands.prefix(Simulation.maxSpellCommandsPerTick))
        }

        makeChunkStorageUnique()
        // Free snapshot tables let go of chunk buffers before any cell write,
        // so the live chunks can write their spare buffers again.
        snapshotAssemblyCache.clearFreeSpares()
        // Enable stamping during this advance. Stamps use nextTick (the in-progress tick)
        // so the end-of-tick sleep check can compare against tick (which will be nextTick).
        isAdvancing = true
        dirtyChunks.removeAll(keepingCapacity: true)
        dirtyGeneration &+= 1
        removedChunksThisTick.removeAll()
        // Brush strokes first, so a spell cast on the same tick wins its cells.
        applyPaintStrokes(paintStrokes.removeValue(forKey: nextTick) ?? [])
        for command in tickCommands {
            writeBrushCell(command.material, at: command.position)
        }

        // Process entity commands (rigid body spawn/remove/impulse) after material commands.
        let tickEntityCommands = entityCommands.removeValue(forKey: nextTick) ?? []
        for entityCommand in tickEntityCommands {
            switch entityCommand {
            case .spawn(let id, let width, let height, let position, let velocity, let angle, let mass, let restitution, let lifetimeTicks):
                let body = RigidBodyEntity(
                    id: id,
                    width: width,
                    height: height,
                    position: position,
                    velocity: velocity,
                    angle: angle,
                    angularVelocity: .zero,
                    mass: mass,
                    restitution: restitution,
                    lifetimeTicks: lifetimeTicks
                )
                // Insert sorted by ID for deterministic iteration order
                let insertIndex = rigidBodies.firstIndex { $0.id > id } ?? rigidBodies.endIndex
                rigidBodies.insert(body, at: insertIndex)

            case .remove(let id):
                rigidBodies.removeAll { $0.id == id }

            case .applyImpulse(let id, let impulse, _):
                // Find body and apply impulse (instantaneous velocity change)
                if let index = rigidBodies.firstIndex(where: { $0.id == id }) {
                    rigidBodies[index].velocity = rigidBodies[index].velocity &+ impulse
                }
            }
        }

        applyMaterialThrows(tick: nextTick, activeChunks: activeChunks)

        // Shared MovedTracker backed by per-chunk stamp arrays.
        // Readers hold the live chunk table so mid-pass allocations are visible.
        let table = chunkTable
        let currentTick = nextTick
        let worldRectContains = worldRect.contains
        // Single source of truth for per-cell stamp access via live chunk storage.
        // Reads see mutations from earlier cells because the closures read the
        // live chunk table.
        let stampContains: (ChunkPosition, Int) -> Bool = { [table, worldRect, worldRectContains, currentTick] chunkPos, localIndex in
            if worldRectContains(chunkPos) {
                let slot = (chunkPos.y - worldRect.y.lowerBound) * worldRect.x.count
                    + (chunkPos.x - worldRect.x.lowerBound)
                guard let chunk = table.slots[slot], let stamp = chunk.movedStamp else { return false }
                return stamp[localIndex] == currentTick
            } else {
                guard let chunk = table.overflow[chunkPos], let stamp = chunk.movedStamp else { return false }
                return stamp[localIndex] == currentTick
            }
        }
        let stampInsert: (ChunkPosition, Int) -> Void = { [table, worldRect, worldRectContains, currentTick] chunkPos, localIndex in
            if worldRectContains(chunkPos) {
                let slot = (chunkPos.y - worldRect.y.lowerBound) * worldRect.x.count
                    + (chunkPos.x - worldRect.x.lowerBound)
                guard let chunk = table.slots[slot] else { return }
                if chunk.movedStamp == nil {
                    chunk.movedStamp = [UInt64](repeating: 0, count: SimulationGrid.cellCount)
                }
                chunk.movedStamp![localIndex] = currentTick
            } else {
                guard let chunk = table.overflow[chunkPos] else { return }
                if chunk.movedStamp == nil {
                    chunk.movedStamp = [UInt64](repeating: 0, count: SimulationGrid.cellCount)
                }
                chunk.movedStamp![localIndex] = currentTick
            }
        }
        var moved = MovedTracker(
            containsCheck: { pos in
                let (chunkPos, localIndex) = SimulationGrid.locate(pos)
                return stampContains(chunkPos, localIndex)
            },
            insertCell: { pos in
                let (chunkPos, localIndex) = SimulationGrid.locate(pos)
                stampInsert(chunkPos, localIndex)
            }
        )

        // Reset explosion damage for this tick.
        explosionDamageEvents.removeAll(keepingCapacity: true)
        // Reset projectile paths for this tick.
        lastProjectilePaths.removeAll(keepingCapacity: true)

        // The material pass runs four checkerboard phases of tiles on the
        // schedule's workers.
        // Material-contact audio is detected only with a sink.
        let collectsContacts = audioPlayback != nil
        if collectsContacts { resetContactCandidates() }
        let characterBucket = characterPosition.map(ContactBucket.init(containing:))
        tickPassHook?(.prelude)
        isRunningMaterialPass = true
        advancePhasedMaterialPass(workerCount: schedule.phasedWorkerCount, activeChunks: activeChunks, nextTick: nextTick,
                                  collectsContacts: collectsContacts, characterBucket: characterBucket)
        isRunningMaterialPass = false
        publishChunkFlows(flowRecorder.finish())
        if collectsContacts {
            offerSupportedSplashes(activeChunks: activeChunks)
            drainContactCandidates(nextTick: nextTick)
        }
        tickPassHook?(.flowAndContacts)

        // HEAT EXCHANGE PASS: after the material pass, so it sees where the
        // cells are now; before the explosions, so a blast's heat waits a tick.
        runThermalExchangePass(tick: nextTick, workerCount: schedule.phasedWorkerCount, activeChunks: activeChunks,
                               exchangesWithAmbient: exchangesWithAmbient)
        tickPassHook?(.thermalExchange)

        // Process pending explosions FIFO after material pass, before tick publish.
        // Bounded by maxChainDepth: requests beyond the depth cap are dropped,
        // not carried over — the queue is not part of saved state and must not
        // leak across ticks (save/restore would silently lose them).
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        var allFlashCells: [CellPosition] = []
        // The painted blast goes first and counts its cells apart, so the
        // chain explosions it starts keep the whole per-tick cap.
        if let painted = paintedBlasts.removeValue(forKey: nextTick) {
            var paintedCellCount = 0
            let result = applyExplosion(input: painted, tick: nextTick, explodedCells: &explodedCells, blastCellCount: &paintedCellCount, cellBudget: .max, activeChunks: activeChunks)
            allFlashCells.append(contentsOf: result.blastFlash)
        }
        let blastFlashCells = processPendingExplosions(tick: nextTick, explodedCells: &explodedCells, blastCellCount: &blastCellCount, activeChunks: activeChunks)
        allFlashCells.append(contentsOf: blastFlashCells)
        // pendingExplosions is drained inside processPendingExplosions via drainPendingExplosions

        // Mark the destroyed and crumbled (claimed) cells as moved this tick.
        moved.formUnion(Array(explodedCells))
        tickPassHook?(.explosions)

        // PROJECTILE PASS: advance projectiles after explosions, before tick publish.
        // Returns projectile-triggered flash cells for accumulation into allFlashCells.
        let projectileFlashCells = advanceProjectiles(tick: nextTick, moved: &moved, activeChunks: activeChunks)
        allFlashCells.append(contentsOf: projectileFlashCells)
        tickPassHook?(.projectiles)

        // DEBRIS PASS: advance debris particles after projectiles, before tick publish
        advanceDebris(tick: nextTick, moved: &moved, activeChunks: activeChunks)
        tickPassHook?(.debris)

        // RIGID BODY PASS: advance rigid bodies after debris, before tick publish
        let rigidBodyFlash = advanceRigidBodies(tick: nextTick, moved: &moved, activeChunks: activeChunks)
        allFlashCells.append(contentsOf: rigidBodyFlash)
        tickPassHook?(.rigidBodies)

        tick = nextTick

        // Flash retention rule: replace lastBlastFlash only when new flash cells
        // exist this tick; otherwise keep previous flash and its original tick;
        // clear when expired (nextTick - tick >= maxLifetimeTicks).
        if !allFlashCells.isEmpty {
            lastBlastFlash = BlastFlash(cells: allFlashCells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }, tick: nextTick)
        } else if nextTick - lastBlastFlash.tick >= BlastFlash.maxLifetimeTicks {
            lastBlastFlash = BlastFlash(cells: [], tick: nextTick)
        }
        // else: keep previous lastBlastFlash and its original tick

        // Disable stamping; from here on, set() writes must NOT stamp.
        isAdvancing = false
        tickPassHook?(.flashRetention)

        // End of tick: chunks not touched this tick go to sleep,
        // unless they contain acting cells (which consume RNG draws even when resting).
        // Chunks touched by commands or physics keep their dirty rect so their
        // effects propagate next tick.
        // Also wake any acting chunks that are currently asleep (dirtyRect == nil)
        // — they must run to consume their RNG draws and not diverge the digest.
        // In-rect chunks from the allocated-slot index
        for slot in allocatedSlots {
            guard let contents = chunks[slot] else { continue }
            if contents.lastTouchedTick != tick {
                if contents.actingCellCount == 0 {
                    contents.dirtyRect = nil
                    contents.releaseArraySpares(unlessWritableAt: tick)
                    let chunkX = worldRect.x.lowerBound + slot % worldRect.width
                    let chunkY = worldRect.y.lowerBound + slot / worldRect.width
                    let chunkPos = ChunkPosition(x: chunkX, y: chunkY)
                    // A chunk that only exchanged heat sleeps but is still published.
                    if contents.heatExchangeWritableTick != tick {
                        dirtyChunks.remove(chunkPos)
                        contents.dirtyGeneration = 0
                    }
                } else if contents.dirtyRect == nil {
                    // Acting chunk was asleep — wake it with a full rect so all
                    // its occupied cells are visited and take their keyed draws.
                    contents.dirtyRect = ChunkRect(minX: 0, maxX: Self.chunkWidth - 1,
                                                     minY: 0, maxY: Self.chunkWidth - 1)
                }
            }
        }

        // Overflow chunks from dictionary
        for (chunk, contents) in overflowChunks {
            if contents.lastTouchedTick != tick {
                if contents.actingCellCount == 0 {
                    contents.dirtyRect = nil
                    contents.releaseArraySpares(unlessWritableAt: tick)
                    if contents.heatExchangeWritableTick != tick {
                        dirtyChunks.remove(chunk)
                        contents.dirtyGeneration = 0
                    }
                } else if contents.dirtyRect == nil {
                    contents.dirtyRect = ChunkRect(minX: 0, maxX: Self.chunkWidth - 1,
                                                     minY: 0, maxY: Self.chunkWidth - 1)
                }
            }
        }
        tickPassHook?(.chunkSleep)
    }

    func isInBounds(_ position: CellPosition) -> Bool {
        Self.coordinateBounds.contains(position.x) && Self.coordinateBounds.contains(position.y)
    }

    public func material(at position: CellPosition) -> Material {
        let (chunkPos, index) = SimulationGrid.locate(position)
        return chunk(at: chunkPos)?.cells.storage[index] ?? .empty
    }

    func thermalState(at position: CellPosition) throws -> ThermalCellState {
        try SimulationGrid.validate(position)
        return thermalUnchecked(at: position)
    }

    func motionState(at position: CellPosition) throws -> MaterialMotionState {
        try SimulationGrid.validate(position)
        let (chunkPos, index) = SimulationGrid.locate(position)
        guard let c = chunk(at: chunkPos), c.cells.storage[index] != .empty else { return .zero }
        return MaterialMotionState(
            velocityYQ8: c.velocityYQ8.storage[index],
            travelRemainderQ8: c.travelRemainderQ8.storage[index]
        )
    }

    /// Writes one brushed or cast cell in the command phase.
    private mutating func writeBrushCell(_ material: Material, at position: CellPosition) {
        // Repainting a material onto itself is a held brush or pour, not a
        // replacement: keep its motion or the stream would hang in place.
        let heldMotion = material != .empty
            && self.material(at: position) == material
            ? motionUnchecked(at: position) : .zero
        set(material, at: position)
        if heldMotion != .zero {
            setMotionState(heldMotion, at: position)
        }
    }

    /// Applies a tick's strokes in queue order. A maximal run of consecutive
    /// strokes that write alike is filled once as the union of its rows: a
    /// brush write is idempotent per cell and reads no other cell, so each
    /// cell ends as if the run's strokes applied one by one.
    private mutating func applyPaintStrokes(_ strokes: [PaintStroke]) {
        var start = strokes.startIndex
        while start < strokes.endIndex {
            var end = start + 1
            while end < strokes.endIndex, strokes[end].writesAlike(strokes[start]) {
                end += 1
            }
            if end - start == 1 {
                applyPaintStroke(strokes[start])
            } else {
                let first = strokes[start]
                fillBrushRows(PaintStroke.unionRows(of: strokes[start..<end]), material: first.material,
                              clip: first.clip, characterBody: first.characterBody)
            }
            start = end
        }
    }

    private mutating func applyPaintStroke(_ stroke: PaintStroke) {
        fillBrushRows(BrushShape.strokeRows(from: stroke.from, to: stroke.to, radius: stroke.radius),
                      material: stroke.material, clip: stroke.clip, characterBody: stroke.characterBody)
    }

    private mutating func fillBrushRows(_ rows: [BrushRow], material: Material, clip: ChunkRegion?,
                                        characterBody: CellRect?) {
        let blockedBody = material.blocksCharacter ? characterBody : nil
        for row in rows {
            for x in row.x {
                let cell = CellPosition(x: x, y: row.y)
                if let clip, !clip.contains(ChunkPosition(cell: cell)) { continue }
                if let blockedBody, blockedBody.contains(cell) { continue }
                writeBrushCell(material, at: cell)
            }
        }
    }

    private func motionUnchecked(at position: CellPosition) -> MaterialMotionState {
        let (chunkPos, index) = SimulationGrid.locate(position)
        guard let c = chunk(at: chunkPos) else { return .zero }
        return MaterialMotionState(
            velocityYQ8: c.velocityYQ8.storage[index],
            travelRemainderQ8: c.travelRemainderQ8.storage[index]
        )
    }

    mutating func setMotionState(_ state: MaterialMotionState, at position: CellPosition) {
        let (chunkPos, index) = SimulationGrid.locate(position)
        guard let c = chunkMutating(at: chunkPos, create: false) else { return }
        guard c.cells.storage[index] != .empty else { return }
        guard c.velocityYQ8.storage[index] != state.velocityYQ8
                || c.travelRemainderQ8.storage[index] != state.travelRemainderQ8 else { return }
        if isAdvancing { c.lastTouchedTick = tick &+ 1 }
        let previous = storedCell(of: c, at: index)
        c.velocityYQ8.write { $0[index] = state.velocityYQ8 }
        c.travelRemainderQ8.write { $0[index] = state.travelRemainderQ8 }
        publishIfChanged(chunk: c, at: chunkPos, index: index, previous: previous)
        // Wake: expand dirty rect and flag external write for streamed residency
        wakeChunk(at: position)
    }

    @discardableResult
    mutating func setThermalState(_ state: ThermalCellState, at position: CellPosition) throws -> Bool {
        try SimulationGrid.validate(position)
        guard material(at: position) != .empty else { return false }
        let (chunkPos, index) = SimulationGrid.locate(position)
        guard let c = chunkMutating(at: chunkPos, create: true) else { return false }
        let previous = storedCell(of: c, at: index)
        c.thermalStates.write { $0[index] = state }
        c.warmTileRows.note(state, atIndex: index, ambients: c.tileAmbients)
        publishIfChanged(chunk: c, at: chunkPos, index: index, previous: previous)
        // Wake: expand dirty rect and flag external write for streamed residency
        wakeChunk(at: position)
        return true
    }

    func thermalUnchecked(at position: CellPosition) -> ThermalCellState {
        let (chunkPos, index) = SimulationGrid.locate(position)
        return chunk(at: chunkPos)?.thermalStates.storage[index] ?? .zero
    }

    /// The ambient temperature of the tile that holds `position`.
    func ambientTemperature(at position: CellPosition) -> Int16 {
        let (chunkPosition, index) = SimulationGrid.locate(position)
        return (chunk(at: chunkPosition)?.tileAmbients ?? ambientField.tileAmbients(of: chunkPosition))[cellIndex: index]
    }

    /// Takes the ambient field into every chunk: the values of its tiles and the
    /// row bits, which mark the cells off those values. No cell changes.
    private mutating func refreshTileAmbients() {
        makeChunkStorageUnique()
        func refresh(_ chunk: SimulationChunk, at position: ChunkPosition) {
            let ambients = ambientField.tileAmbients(of: position)
            guard ambients != chunk.tileAmbients else { return }
            chunk.tileAmbients = ambients
            chunk.warmTileRows = WarmTileRows()
            let cells = chunk.cells.storage
            let thermalStates = chunk.thermalStates.storage
            for index in cells.indices where cells[index] != .empty {
                chunk.warmTileRows.note(thermalStates[index], atIndex: index, ambients: ambients)
            }
        }
        for slot in allocatedSlots {
            if let chunk = chunks[slot] { refresh(chunk, at: position(ofSlot: slot)) }
        }
        for (position, chunk) in overflowChunks {
            refresh(chunk, at: position)
        }
    }

    /// Writes one cell. `thermal` nil gives it the material's start state in the
    /// tile it lies in; a value, `.zero` included, is stored exactly. An empty
    /// cell carries none.
    mutating func set(_ material: Material, at position: CellPosition,
                      thermal: ThermalCellState? = nil) {
        let (chunkPos, index) = SimulationGrid.locate(position)
        guard let c = chunkMutating(at: chunkPos, create: material != .empty) else { return }
        let previous = storedCell(of: c, at: index)
        let previousMaterial = previous.material

        // Indestructible guard: no-op if trying to overwrite an indestructible material.
        if previousMaterial.isIndestructible {
            return
        }
        // Stamp only during advance (matches old touchedChunksThisTick semantics).
        // Stamps nextTick (in-progress tick) so end-of-tick sleep check compares
        // against `tick` (already advanced) — chunk touched this tick stays awake.
        if isAdvancing {
            c.lastTouchedTick = tick &+ 1
        }

        let newThermal = PhasedWorker.storedThermalState(thermal, of: material,
                                                         ambient: c.tileAmbients[cellIndex: index])
        c.thermalStates.write { $0[index] = newThermal }
        if material != .empty { c.warmTileRows.note(newThermal, atIndex: index, ambients: c.tileAmbients) }
        c.velocityYQ8.write { $0[index] = 0 }
        c.travelRemainderQ8.write { $0[index] = 0 }
        guard previousMaterial != material else {
            // Thermal-only write: no material change, but thermal changes wake the chunk.
            publishIfChanged(chunk: c, at: chunkPos, index: index, previous: previous)
            // Wake: expand dirty rect and flag external write for streamed residency
            wakeChunk(at: position)
            return
        }
        c.cells.write { $0[index] = material }
        publishIfChanged(chunk: c, at: chunkPos, index: index, previous: previous)
        // Wake before any deallocation: a removed chunk would wake no neighbour
        // and would not be flagged as externally written.
        wakeChunk(at: position)
        if previousMaterial == .empty {
            c.occupiedCount += 1
        } else if material == .empty {
            c.occupiedCount -= 1
        }
        // Track acting cell count for sleep eligibility.
        if MaterialBehavior.acts(for: previousMaterial) {
            c.actingCellCount -= 1
            c.actingRows[index / Self.chunkWidth] &= ~(UInt64(1) << UInt64(index % Self.chunkWidth))
        }
        if MaterialBehavior.acts(for: material) {
            c.actingCellCount += 1
            c.actingRows[index / Self.chunkWidth] |= UInt64(1) << UInt64(index % Self.chunkWidth)
        }
        if c.occupiedCount == 0 {
            deallocateChunk(at: chunkPos)
        }
    }

    /// Marks `position`'s cell dirty (changed or may change next tick), expanding
    /// by one cell in all directions and clamping to chunk bounds. Waking does
    /// NOT publish: a chunk enters `dirtyChunks` only when `publishIfChanged`
    /// sees its stored per-cell data actually differ. If the expanded rect touches
    /// a chunk edge, the neighbor chunk across that edge is also woken so
    /// boundary-crossing activity is simulated next tick — but again not published
    /// unless its own cells change. Chunks created here are lazy — same allocation
    /// discipline as `set()`.
    private mutating func wakeChunk(at position: CellPosition) {
        let (chunkPos, index) = SimulationGrid.locate(position)
        let localX = index % Self.chunkWidth
        let localY = index / Self.chunkWidth
        guard let c = chunkMutating(at: chunkPos, create: false) else { return }
        if !isRunningMaterialPass, streamedResidency != nil {
            streamedResidency!.flagExternalWrite(chunkPos)
        }
        var rect = c.dirtyRect ?? ChunkRect(
            minX: localX, maxX: localX, minY: localY, maxY: localY)
        rect.minX = min(rect.minX, localX - 1)
        rect.maxX = max(rect.maxX, localX + 1)
        rect.minY = min(rect.minY, localY - 1)
        rect.maxY = max(rect.maxY, localY + 1)
        rect.minX = max(rect.minX, 0)
        rect.maxX = min(rect.maxX, Self.chunkWidth - 1)
        rect.minY = max(rect.minY, 0)
        rect.maxY = min(rect.maxY, Self.chunkWidth - 1)
        c.dirtyRect = rect

        // Edge wake: if rect touches a chunk boundary, wake the neighbor too.
        // The neighbour is published only when its own cells actually change
        // (via publishIfChanged at its own write path), not here.
        if rect.minX == 0 {
            wakeEdgeNeighbour(chunk: ChunkPosition(x: chunkPos.x - 1, y: chunkPos.y), localX: Self.chunkWidth - 1, localY: localY)
        }
        if rect.maxX == Self.chunkWidth - 1 {
            wakeEdgeNeighbour(chunk: ChunkPosition(x: chunkPos.x + 1, y: chunkPos.y), localX: 0, localY: localY)
        }
        if rect.minY == 0 {
            wakeEdgeNeighbour(chunk: ChunkPosition(x: chunkPos.x, y: chunkPos.y - 1), localX: localX, localY: Self.chunkWidth - 1)
        }
        if rect.maxY == Self.chunkWidth - 1 {
            wakeEdgeNeighbour(chunk: ChunkPosition(x: chunkPos.x, y: chunkPos.y + 1), localX: localX, localY: 0)
        }
        // Diagonal neighbors: wake corner cells of diagonal chunks when the
        // rect touches a corner of this chunk.
        if rect.minX == 0 && rect.minY == 0 {
            wakeEdgeNeighbour(chunk: ChunkPosition(x: chunkPos.x - 1, y: chunkPos.y - 1), localX: Self.chunkWidth - 1, localY: Self.chunkWidth - 1)
        }
        if rect.maxX == Self.chunkWidth - 1 && rect.minY == 0 {
            wakeEdgeNeighbour(chunk: ChunkPosition(x: chunkPos.x + 1, y: chunkPos.y - 1), localX: 0, localY: Self.chunkWidth - 1)
        }
        if rect.minX == 0 && rect.maxY == Self.chunkWidth - 1 {
            wakeEdgeNeighbour(chunk: ChunkPosition(x: chunkPos.x - 1, y: chunkPos.y + 1), localX: Self.chunkWidth - 1, localY: 0)
        }
        if rect.maxX == Self.chunkWidth - 1 && rect.maxY == Self.chunkWidth - 1 {
            wakeEdgeNeighbour(chunk: ChunkPosition(x: chunkPos.x + 1, y: chunkPos.y + 1), localX: 0, localY: 0)
        }
    }

    private func storedCell(of chunk: SimulationChunk, at index: Int) -> StoredCell {
        StoredCell(material: chunk.cells.storage[index],
                   thermal: chunk.thermalStates.storage[index],
                   velocityYQ8: chunk.velocityYQ8.storage[index],
                   travelRemainderQ8: chunk.travelRemainderQ8.storage[index])
    }

    /// Sole publication gate for serial cell writes outside the phased merge
    /// (`set`, `setThermalState`, `setMotionState`): publishes the chunk only
    /// when the cell differs from `previous`, captured before the write.
    private mutating func publishIfChanged(chunk: SimulationChunk, at position: ChunkPosition,
                                           index: Int, previous: StoredCell) {
        guard storedCell(of: chunk, at: index) != previous else { return }
        insertDirty(chunk, at: position)
    }

    /// Widens a neighbor chunk's dirty rect at one cell (used for edge wake).
    /// Wakes only — does NOT call `insertDirty` or recursively wake further neighbors.
    private mutating func wakeEdgeNeighbour(chunk: ChunkPosition, localX: Int, localY: Int) {
        guard let c = chunkMutating(at: chunk, create: false) else { return }
        var rect = c.dirtyRect ?? ChunkRect(
            minX: localX, maxX: localX, minY: localY, maxY: localY)
        rect.minX = min(rect.minX, localX - 1)
        rect.maxX = max(rect.maxX, localX + 1)
        rect.minY = min(rect.minY, localY - 1)
        rect.maxY = max(rect.maxY, localY + 1)
        rect.minX = max(rect.minX, 0)
        rect.maxX = min(rect.maxX, Self.chunkWidth - 1)
        rect.minY = max(rect.minY, 0)
        rect.maxY = min(rect.maxY, Self.chunkWidth - 1)
        c.dirtyRect = rect
    }

    /// Inserts `position` into `dirtyChunks` once per `dirtyGeneration`.
    /// `deallocateChunk` also inserts, directly.
    private mutating func insertDirty(_ chunk: SimulationChunk, at position: ChunkPosition) {
        guard chunk.dirtyGeneration != dirtyGeneration else { return }
        chunk.dirtyGeneration = dirtyGeneration
        dirtyChunks.insert(position)
    }

    /// Spawns a new projectile from the given blueprint at the origin toward the target.
    /// Returns the projectile ID if successful.
    public mutating func spawnProjectile(blueprint: ProjectileBlueprint, origin: CellPosition, target: CellPosition, owner: ProjectileOwner = .world) -> UInt64 {
        spawnProjectile(blueprint: blueprint, origin: origin, target: target, owner: owner,
                        payloadDepth: ProjectileBlueprint.maxPayloadDepth)
    }

    /// Spawns a projectile that may release `payloadDepth` more payload hops;
    /// a released payload spawns one hop lower.
    mutating func spawnProjectile(blueprint: ProjectileBlueprint, origin: CellPosition, target: CellPosition,
                                  owner: ProjectileOwner, payloadDepth: UInt8) -> UInt64 {
        let dx = target.x - origin.x
        let dy = target.y - origin.y
        let distance = max(abs(dx), abs(dy))
        // A blueprint without speed (a modifier) cannot fly: refuse it rather
        // than spawn a projectile that expires before its first tick.
        guard distance > 0, blueprint.lifetimeTicks > 0 else { return 0 }

        // Initial velocity direction normalized to Q8, scaled by speed
        let speedQ8 = Int32(blueprint.speed)
        let vx = Int32((Int64(dx) * Int64(speedQ8) + Int64(distance / 2)) / Int64(distance))
        let vy = Int32((Int64(dy) * Int64(speedQ8) + Int64(distance / 2)) / Int64(distance))

        let lifetime = UInt16(blueprint.lifetimeTicks)
        let entity = ProjectileEntity(
            id: nextProjectileId,
            blueprintId: blueprint.id,
            position: FixedPoint.fromCells(x: origin.x, y: origin.y),
            velocity: FixedPoint(x: vx, y: vy),
            gravityFactor: blueprint.gravityFactor,
            maxSpeed: blueprint.speed,
            lifetimeTicks: lifetime,
            damageBonus: blueprint.damageBonus,
            owner: owner,
            flags: blueprint.flags,
            maxRange: blueprint.maxRange,
            payloadTrigger: blueprint.payloadTrigger,
            payloadBlueprintId: blueprint.payloadBlueprintId,
            payloadModifiers: blueprint.payloadModifiers,
            nestedPayloads: blueprint.nestedPayloads,
            payloadDepth: payloadDepth
        )
        nextProjectileId &+= 1
        projectiles.append(entity)

        // Emit audio event for spell cast (non-blocking, host handles playback).
        // Projectile initial velocity converted from Q8 FixedPoint to cells/tick,
        // clamped to Int8 range for CellVelocity.
        let projectileVx = entity.velocity.x / 256
        let projectileVy = entity.velocity.y / 256
        let projectileVelocity = CellVelocity(
            dx: Int8(clamping: projectileVx),
            dy: Int8(clamping: projectileVy)
        )
        audioPlayback?.play(.spellCast(origin: origin, spellId: blueprint.id, velocity: projectileVelocity, tick: self.tick))

        return entity.id
    }

    /// Hook: emits a creature hurt audio event.
    /// Called from CreatureTick.advance when a creature takes damage (wired by `audio-creature`).
    /// `velocity` is the creature's current velocity (cells/tick), clamped to Int8 range.
    /// `kind` is the creature's species kind for per-species vocal resolution.
    public mutating func emitCreatureHurtAudio(creatureId: UInt64, position: CellPosition, damage: Int, velocity: CellVelocity, kind: Creature.Kind) {
        audioPlayback?.play(.creatureHurt(creatureId: creatureId, position: position, damage: damage, velocity: velocity, kind: kind, tick: self.tick))
    }

    /// Hook: emits a creature death audio event.
    /// Called from CreatureTick.advance when a creature dies (wired by `audio-creature`).
    /// `velocity` is the creature's velocity at death (cells/tick), clamped to Int8 range.
    /// `kind` is the creature's species kind for per-species vocal resolution.
    public mutating func emitCreatureDeathAudio(creatureId: UInt64, position: CellPosition, velocity: CellVelocity, kind: Creature.Kind) {
        audioPlayback?.play(.creatureDeath(creatureId: creatureId, position: position, velocity: velocity, kind: kind, tick: self.tick))
    }

    /// Emits an ambient biome bed audio event.
    /// Called from `CaveRun.setAudioPlayback` when a biome is entered.
    public mutating func emitAmbientBedAudio(biome: String) {
        audioPlayback?.play(.ambientBed(biome: biome, tick: self.tick))
    }

    /// Emits an ambient stop audio event.
    /// Called from `CaveRun.enterSanctuary` when the biome bed must be silenced.
    public mutating func emitAmbientStopAudio() {
        audioPlayback?.play(.ambientStop(tick: self.tick))
    }

    /// Emits the player's hurt audio event.
    /// Called from `CaveRun.flushPlayerAudio` at the end of a tick.
    public mutating func emitPlayerHurtAudio(position: CellPosition, damage: Int) {
        audioPlayback?.play(.playerHurt(position: position, damage: damage, tick: self.tick))
    }

    /// Emits the player's death audio event. Called from `CaveRun.killPlayer`.
    public mutating func emitPlayerDeathAudio(position: CellPosition) {
        audioPlayback?.play(.playerDeath(position: position, tick: self.tick))
    }

    /// Emits a gold pickup audio event.
    /// Called from `CaveRun.flushPlayerAudio` at the end of a tick.
    public mutating func emitGoldPickupAudio(position: CellPosition, cells: Int) {
        audioPlayback?.play(.goldPickup(position: position, cells: cells, tick: self.tick))
    }

    /// Emits a spell hit audio event.
    /// Called from `CreatureTick.advance` when a projectile damages a creature.
    public mutating func emitSpellHitAudio(position: CellPosition) {
        audioPlayback?.play(.spellHit(position: position, tick: self.tick))
    }

    /// Emits a flask throw audio event. Called from `CaveRun.throwFlask`.
    public mutating func emitFlaskThrowAudio(impact: CellPosition) {
        audioPlayback?.play(.flaskThrow(impact: impact, tick: self.tick))
    }

    /// Emits a flask collect audio event, at most once per `flaskAudioIntervalTicks`.
    public mutating func emitFlaskCollectAudio(position: CellPosition, material: Material) {
        guard let playback = audioPlayback else { return }
        guard Self.isFlaskAudioDue(last: lastFlaskCollectAudioTick, tick: self.tick) else { return }
        lastFlaskCollectAudioTick = self.tick
        playback.play(.flaskCollect(position: position, material: material, tick: self.tick))
    }

    /// Emits a flask pour audio event, at most once per `flaskAudioIntervalTicks`.
    public mutating func emitFlaskPourAudio(position: CellPosition, material: Material) {
        guard let playback = audioPlayback else { return }
        guard Self.isFlaskAudioDue(last: lastFlaskPourAudioTick, tick: self.tick) else { return }
        lastFlaskPourAudioTick = self.tick
        playback.play(.flaskPour(position: position, material: material, tick: self.tick))
    }

    private static func isFlaskAudioDue(last: UInt64?, tick: UInt64) -> Bool {
        guard let last else { return true }
        return tick < last || tick - last >= flaskAudioIntervalTicks
    }

    /// Advances all projectiles for the current tick.
    /// Handles standard projectiles, digging projectiles, and explosive projectiles.
    /// Explosions from projectiles are enqueued to `pendingExplosions` and drained
    /// within the same tick (bounded by maxChainDepth) so gunpowder chains process immediately.
    ///
    /// Payloads: a carrier with a payload trigger releases its payload spell at
    /// most once (`ProjectileEntity.takePayloadRelease`). Releases are collected
    /// during the loop and spawned after it, in carrier order, as the registry
    /// blueprint with its gap's stat modifiers applied, flying along the
    /// carrier's velocity with the carrier's owner.
    /// A payload starts at age 0 and first moves on the next tick. It takes the
    /// carrier's first `nestedPayloads` link as its own trigger and payload and
    /// the remaining links as its own, and spawns one `payloadDepth` lower; at
    /// depth 0 it releases nothing. A release outside the world, with an
    /// unknown id, or with zero velocity spawns nothing and ends the chain.
    mutating func advanceProjectiles(tick: UInt64, moved: inout MovedTracker, activeChunks: ChunkRegion?) -> [CellPosition] {
        guard !projectiles.isEmpty else { return [] }

        // Material lookup closure
        let materialAt: (CellPosition) -> Material = { pos in
            self.material(at: pos)
        }

        // Bounds check closure for standard projectiles (isInBounds only).
        // Digging projectiles also use isInBounds (world edge = stop).
        let canVisit: (CellPosition) -> Bool = { pos in
            self.isInBounds(pos)
        }

        var impactedEntities: [(projectile: ProjectileEntity, impactCell: CellPosition, blueprint: ProjectileBlueprint)] = []
        var stillActive: [ProjectileEntity] = []
        stillActive.reserveCapacity(projectiles.count)
        var payloadReleases: [(blueprintId: String, cell: CellPosition, velocity: FixedPoint, owner: ProjectileOwner,
                               modifiers: [StatModifier], nested: [PayloadLink], depth: UInt8)] = []

        for var entity in projectiles {
            guard let blueprint = RecipeRegistry.blueprintById[entity.blueprintId] else {
                stillActive.append(entity)
                continue
            }

            if blueprint.flags.contains(.digging) {
                // Digging projectile: custom Bresenham path that removes soft materials.
                let (impact, _) = entity.advanceDigging(
                    canVisit: canVisit,
                    materialAt: materialAt,
                    blueprint: blueprint,
                    moved: &moved
                )
                // Record the path this tick for creature hit detection.
                if !entity.lastPath.isEmpty {
                    lastProjectilePaths.append((projectileId: entity.id, cells: entity.lastPath,
                                                damageType: blueprint.damageType,
                                                damageBonus: entity.damageBonus,
                                                owner: entity.owner))
                }
                // Before the copy is stored, so `payloadFired` persists.
                if let cell = entity.takePayloadRelease(impactCell: impact),
                   let payloadId = entity.payloadBlueprintId {
                    payloadReleases.append((payloadId, cell, entity.velocity, entity.owner,
                                            entity.payloadModifiers, entity.nestedPayloads, entity.payloadDepth))
                }
                if let impactCell = impact {
                    impactedEntities.append((entity, impactCell, blueprint))
                } else if entity.lifetimeTicks > 0 && !entity.hasImpacted {
                    stillActive.append(entity)
                }
            } else {
                // Standard projectile (may be explosive, piercing, homing, etc.).
                let owner = entity.owner
                let isFriendlyCell: (CellPosition) -> Bool = { cell in
                    // Friendly body cell: ownerBody contains it AND the shot has an owner
                    owner != .world && ownerBody?.contains(cell) == true
                }
                let impact = entity.advance(canVisit: canVisit, materialAt: materialAt,
                                            blueprint: blueprint,
                                            isFriendlyCell: isFriendlyCell)
                // Record the path this tick for creature hit detection.
                if !entity.lastPath.isEmpty {
                    lastProjectilePaths.append((projectileId: entity.id, cells: entity.lastPath,
                                                damageType: blueprint.damageType,
                                                damageBonus: entity.damageBonus,
                                                owner: entity.owner))
                }
                // Before the copy is stored, so `payloadFired` persists.
                if let cell = entity.takePayloadRelease(impactCell: impact),
                   let payloadId = entity.payloadBlueprintId {
                    payloadReleases.append((payloadId, cell, entity.velocity, entity.owner,
                                            entity.payloadModifiers, entity.nestedPayloads, entity.payloadDepth))
                }
                if let impactCell = impact {
                    impactedEntities.append((entity, impactCell, blueprint))
                } else if entity.lifetimeTicks > 0 && !entity.hasImpacted {
                    stillActive.append(entity)
                }
            }

            // Fuse expiry detonation for explosive projectiles.
            // Triggers when lifetime expires WITHOUT prior impact.
            if blueprint.flags.contains(.explosive) &&
               blueprint.explosionRadius > 0 &&
               entity.lifetimeTicks == 0 && !entity.hasImpacted {
                pendingExplosions.append(ExplosionInput(
                    center: entity.position.cell(),
                    radius: blueprint.explosionRadius,
                    power: blueprint.explosionPower,
                    owner: entity.owner
                ))
            }
        }

        projectiles = stillActive

        // Payload spawns: the carrier's raw Q8 velocity is the aim vector, so
        // the payload flies along the carrier's direction at its own speed.
        for release in payloadReleases {
            guard isInBounds(release.cell),
                  var payload = RecipeRegistry.blueprintById[release.blueprintId] else { continue }
            payload = release.modifiers.reduce(payload) { blueprint, modifier in modifier.apply(to: blueprint) }
            if let next = release.nested.first {
                payload.payloadTrigger = next.trigger
                payload.payloadBlueprintId = next.blueprintId
                payload.payloadModifiers = next.modifiers
                payload.nestedPayloads = Array(release.nested.dropFirst())
            }
            let target = CellPosition(x: release.cell.x + Int(release.velocity.x),
                                      y: release.cell.y + Int(release.velocity.y))
            _ = spawnProjectile(blueprint: payload, origin: release.cell, target: target,
                                owner: release.owner, payloadDepth: release.depth - 1)
        }

        // Impact handling: explosive projectiles enqueue to pendingExplosions;
        // non-explosive projectiles apply their footprint (if in bounds).
        for (projectile, impactCell, blueprint) in impactedEntities {
            if blueprint.flags.contains(.explosive) && blueprint.explosionRadius > 0 {
                // A blast set off inside an indestructible cell spreads from the
                // cell the projectile came from, so it craters the near side.
                var blastOrigin = impactCell
                if self.isInBounds(impactCell) && material(at: impactCell).isIndestructible,
                   let approach = projectile.lastPath.last(where: { $0 != impactCell }) {
                    blastOrigin = approach
                }
                pendingExplosions.append(ExplosionInput(
                    center: impactCell,
                    radius: blueprint.explosionRadius,
                    power: blueprint.explosionPower,
                    blastOrigin: blastOrigin,
                    owner: projectile.owner
                ))
            } else if self.isInBounds(impactCell) {
                let characterBody: Set<CellPosition> = [] // Simulation doesn't know character; CaveRun will handle body rejection
                let resolved = blueprint.footprint.resolve(impact: impactCell, characterBody: characterBody)
                for cell in resolved where self.isInBounds(cell.cell) {
                    set(cell.material, at: cell.cell)
                    moved.insert(cell.cell)
                }
            }
        }

        // Process projectile-triggered explosions from pendingExplosions (same tick, chained).
        var localExplodedCells: Set<CellPosition> = []
        var localBlastCellCount = 0
        var processedCenters: [CellPosition]? = nil
        let (flashCells, _) = drainPendingExplosions(
            tick: tick,
            explodedCells: &localExplodedCells,
            blastCellCount: &localBlastCellCount,
            activeChunks: activeChunks,
            processedCenters: &processedCenters
        )
        let localFlash = flashCells  // Array preserves per-explosion order and duplicates
        moved.formUnion(Array(localExplodedCells))
        // Projectile flash: sorted for digest stability (was already sorted in old code).
        return localFlash.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    /// The live debris, the id the next particle gets, and the queued throws.
    var debrisState: DebrisState {
        DebrisState(particles: debris, nextId: nextDebrisId, queuedThrows: queuedThrows)
    }

    /// Replaces the live debris and the queued throws with `state`.
    mutating func restoreDebris(_ state: DebrisState) {
        debris = state.particles
        nextDebrisId = state.nextId
        queuedThrows = state.queuedThrows
    }

    /// Empties the throw queue into debris: in queue order, then by row from
    /// the bottom, then by column from the left. Runs before the material pass
    /// on one thread, so the result does not depend on the worker count.
    ///
    /// Conservation: every cell taken becomes one particle; a cell that cannot
    /// be thrown stays as it is. The particle starts in the cell above, because
    /// a neighbouring liquid refills the emptied one before debris first moves.
    /// Needing that cell open also limits a throw to surface cells.
    private mutating func applyMaterialThrows(tick: UInt64, activeChunks: ChunkRegion?) {
        guard !queuedThrows.isEmpty else { return }
        let throwsToApply = queuedThrows
        queuedThrows.removeAll()

        var liveThrownCount = debris.reduce(0) { $1.origin == .thrown ? $0 + 1 : $0 }
        for materialThrow in throwsToApply {
            let cells = materialThrow.cells
            let impulse = materialThrow.impulse
            var remainingCells = materialThrow.cellLimit
            for y in cells.minY...cells.maxY {
                for x in cells.minX...cells.maxX where remainingCells > 0 && liveThrownCount < maxLiveThrownDebris {
                    let cell = CellPosition(x: x, y: y)
                    guard isOpenToDebris(cell, activeChunks: activeChunks) else { continue }
                    let cellMaterial = material(at: cell)
                    guard materialThrow.matter.contains(cellMaterial), isCoolEnoughToThrow(cell),
                          isFlyableByDebris(CellPosition(x: x, y: y + 1), activeChunks: activeChunks) else { continue }

                    let roll = blastRoll(at: cell, tick: tick, salt: materialThrowSalt)
                    let velocity = FixedPoint(x: impulse.x + impulse.x.signum() * Int32(roll % 96),
                                              y: impulse.y + Int32((roll >> 32) % 128))
                    set(.empty, at: cell)
                    debris.append(DebrisParticle(id: nextDebrisId, material: cellMaterial,
                                                 position: FixedPoint.fromCells(x: x, y: y + 1), velocity: velocity,
                                                 gravityFactor: debrisGravityFactor,
                                                 lifetimeTicks: debrisLifetimeTicks, origin: .thrown))
                    nextDebrisId &+= 1
                    liveThrownCount += 1
                    remainingCells -= 1
                }
            }
        }
    }

    /// Whether a throw may take the cell: it is not burning and within 20 °C of
    /// the state its material starts in there.
    private func isCoolEnoughToThrow(_ position: CellPosition) -> Bool {
        let state = thermalUnchecked(at: position)
        let start = MaterialBehavior.forMaterial(material(at: position))
            .initialThermalState(ambient: ambientTemperature(at: position))
        return !state.isBurning && abs(Int(state.temperature) - Int(start.temperature)) <= maximumThrowTemperatureOffset
    }

    /// Advances all debris particles for the current tick, in ascending id
    /// order. Runs after projectiles, before tick publish.
    ///
    /// Conservation: a particle stays alive until it puts its material into an
    /// empty cell; it is never dropped and never replaces another material. It
    /// crosses neither a solid cell nor a diagonal corner between two of them.
    mutating func advanceDebris(tick: UInt64, moved: inout MovedTracker, activeChunks: ChunkRegion?) {
        guard !debris.isEmpty else { return }

        var search = DebrisSurfaceSearch()
        var survivors: [DebrisParticle] = []
        survivors.reserveCapacity(debris.count)
        for var particle in debris {
            if let cell = advanceDebrisParticle(&particle, search: &search, activeChunks: activeChunks) {
                assert(material(at: cell) == .empty, "debris deposit would replace matter at \(cell)")
                set(particle.material, at: cell)
                assert(material(at: cell) == particle.material, "debris deposit dropped at \(cell)")
                search.recordDeposit(of: particle.material, at: cell)
                moved.insert(cell)
            } else {
                survivors.append(particle)
            }
        }
        debris = survivors
    }

    /// One particle's turn. Returns the cell its material comes to rest in, or
    /// nil when the particle stays alive.
    private func advanceDebrisParticle(_ particle: inout DebrisParticle, search: inout DebrisSurfaceSearch,
                                       activeChunks: ChunkRegion?) -> CellPosition? {
        var cell = particle.position.cell()
        // Held: its chunk is frozen or evicted, so its lifetime stands still.
        guard isOpenToDebris(cell, activeChunks: activeChunks) else { return nil }

        let material = particle.material
        if particle.lifetimeTicks > 0 {
            particle.lifetimeTicks -= 1
            particle.age += 1
            let target = FixedPoint(
                x: particle.position.x &+ particle.velocity.x,
                y: particle.position.y &+ particle.velocity.y
            )
            particle.velocity.y = particle.velocity.y &- Int32(particle.gravityFactor)

            if isFlyableByDebris(cell, activeChunks: activeChunks) {
                let flight = debrisFlight(of: material, from: cell, to: target.cell(), activeChunks: activeChunks)
                if !flight.isStopped && particle.lifetimeTicks > 0 {
                    particle.position = target
                    return nil
                }
                if let restingCell = flight.restingCell { return restingCell }
                cell = flight.lastCell
            }
            particle.lifetimeTicks = 0
            particle.position = FixedPoint.fromCells(x: cell.x, y: cell.y)
            particle.velocity = FixedPoint(x: 0, y: 0)
        }

        return search.nearestRestingCell(
            from: cell, blocksCharacter: material.blocksCharacter,
            rows: { debrisRows(of: $0, activeChunks: activeChunks) }).cell
    }

    /// What one tick of debris flight met on its way.
    private struct DebrisFlight {
        /// The last cell of the walk the material may rest in, if any.
        var restingCell: CellPosition?
        /// The last cell the particle could fly into.
        var lastCell: CellPosition
        /// Whether something kept the particle from its target cell.
        var isStopped = false
    }

    /// Walks the Bresenham line from `start` to `target` up to the first cell
    /// debris cannot fly into. A diagonal step also needs one of the two cells
    /// beside it, so the walk is always connected through cell edges.
    private func debrisFlight(of material: Material, from start: CellPosition, to target: CellPosition,
                              activeChunks: ChunkRegion?) -> DebrisFlight {
        var flight = DebrisFlight(lastCell: start)
        if isRestable(start, for: material, activeChunks: activeChunks) { flight.restingCell = start }

        let dx = abs(target.x - start.x)
        let dy = abs(target.y - start.y)
        let sx = start.x < target.x ? 1 : -1
        let sy = start.y < target.y ? 1 : -1
        var err = dx - dy
        while flight.lastCell != target {
            let cell = flight.lastCell
            var x = cell.x
            var y = cell.y
            let e2 = 2 * err
            if e2 > -dy { err -= dy; x += sx }
            if e2 < dx { err += dx; y += sy }

            let next = CellPosition(x: x, y: y)
            guard isFlyableByDebris(next, activeChunks: activeChunks),
                  x == cell.x || y == cell.y
                    || isFlyableByDebris(CellPosition(x: x, y: cell.y), activeChunks: activeChunks)
                    || isFlyableByDebris(CellPosition(x: cell.x, y: y), activeChunks: activeChunks) else {
                flight.isStopped = true
                break
            }
            flight.lastCell = next
            if isRestable(next, for: material, activeChunks: activeChunks) { flight.restingCell = next }
        }
        return flight
    }

    /// Whether debris may enter `cell` this tick: inside the world and in a
    /// chunk that is active and resident. An active region implies residency:
    /// `advance` rejects one with a chunk that is not resident.
    private func isOpenToDebris(_ cell: CellPosition, activeChunks: ChunkRegion?) -> Bool {
        guard isInBounds(cell) else { return false }
        let (chunk, _) = SimulationGrid.locate(cell)
        return isOpenToDebris(chunk, activeChunks: activeChunks)
    }

    private func isOpenToDebris(_ chunk: ChunkPosition, activeChunks: ChunkRegion?) -> Bool {
        activeChunks?.contains(chunk) ?? admitsAllocation(at: chunk)
    }

    private func isFlyableByDebris(_ cell: CellPosition, activeChunks: ChunkRegion?) -> Bool {
        guard isOpenToDebris(cell, activeChunks: activeChunks) else { return false }
        switch material(at: cell).properties.phase {
        case .empty, .gas, .energy: return true
        case .static, .powder, .liquid: return false
        }
    }

    /// Whether `material` may come to rest in `cell`: only in an empty one, and
    /// never in the player's body when it blocks the character.
    private func isRestable(_ cell: CellPosition, for material: Material, activeChunks: ChunkRegion?) -> Bool {
        self.material(at: cell) == .empty && isOpenToDebris(cell, activeChunks: activeChunks)
            && !(material.blocksCharacter && ownerBody?.contains(cell) == true)
    }

    /// The cells of one chunk as the search of waiting debris reads them.
    private func debrisRows(of position: ChunkPosition, activeChunks: ChunkRegion?) -> DebrisChunkRows {
        guard isOpenToDebris(position, activeChunks: activeChunks) else { return .closed }
        // The world's edge does not fall on a chunk edge.
        let columns = Self.localCells(of: Self.coordinateBounds, chunkCoordinate: position.x)
        let lines = Self.localCells(of: Self.coordinateBounds, chunkCoordinate: position.y)
        var rows = DebrisChunkRows.closed
        let cells = chunk(at: position)?.cells.storage
        let classes = DebrisChunkRows.classByRawValue
        for y in 0..<Self.chunkWidth where lines & (1 << UInt64(y)) != 0 {
            guard let cells else {
                rows.empty[y] = columns
                continue
            }
            var empty: UInt64 = 0
            var filled: UInt64 = 0
            for x in 0..<Self.chunkWidth {
                let cellClass = classes[Int(cells[y * Self.chunkWidth + x].rawValue)]
                empty |= UInt64(cellClass & DebrisChunkRows.emptyClass) << UInt64(x)
                filled |= UInt64((cellClass & DebrisChunkRows.filledClass) >> 1) << UInt64(x)
            }
            rows.empty[y] = empty & columns
            rows.filled[y] = filled & columns
        }
        if let body = ownerBody {
            let bodyColumns = Self.localCells(of: body.minX...body.maxX, chunkCoordinate: position.x)
            let bodyLines = Self.localCells(of: body.minY...body.maxY, chunkCoordinate: position.y)
            for y in 0..<Self.chunkWidth where bodyLines & (1 << UInt64(y)) != 0 {
                rows.body[y] = bodyColumns
            }
        }
        return rows
    }

    /// Bit n is set when local coordinate n of the chunks at `chunkCoordinate`
    /// on one axis lies inside `range`.
    private static func localCells(of range: ClosedRange<Int>, chunkCoordinate: Int) -> UInt64 {
        let origin = chunkCoordinate * chunkWidth
        let first = max(range.lowerBound - origin, 0)
        let last = min(range.upperBound - origin, chunkWidth - 1)
        guard first <= last else { return 0 }
        return (UInt64.max << UInt64(first)) & (UInt64.max >> UInt64(chunkWidth - 1 - last))
    }

    /// Maximum rigid bodies processed per tick (deterministic cap).
    private static let maxRigidBodiesPerTick = 256

    /// Advances all rigid bodies for the current tick.
    /// Runs after debris, before tick publish.
    /// Collision: swept AABB with sub-stepping against blocking cells (blocksCharacter + sand).
    /// Gravity: applies GravityFactor.default (256 = 1 cell/tick²) to velocity.y.
    /// Returns flash cells (empty for now; reserved for future body-explosion flash).
    mutating func advanceRigidBodies(tick: UInt64, moved: inout MovedTracker, activeChunks: ChunkRegion?) -> [CellPosition] {
        guard !rigidBodies.isEmpty else { return [] }

        // Per-tick cap: keep lowest IDs for determinism.
        if rigidBodies.count > Self.maxRigidBodiesPerTick {
            rigidBodies = Array(rigidBodies.prefix(Self.maxRigidBodiesPerTick))
        }

        var stillActive: [RigidBodyEntity] = []
        stillActive.reserveCapacity(rigidBodies.count)

        for var body in rigidBodies {
            // Decrement lifetime; if it reaches 0 this tick, body despawns.
            if body.lifetimeTicks > 0 {
                if body.age >= body.lifetimeTicks {
                    continue // despawn
                }
            }
            body.age &+= 1

            // Apply gravity (256 = 1 cell/tick² in Q8)
            if body.mass > 0 {
                body.velocity.y = body.velocity.y &- 256
            }

            // If no velocity, just update position and mark moved cells
            if body.velocity.x == 0 && body.velocity.y == 0 {
                let minX = Int(body.position.x >> 8)
                let maxX = Int((body.position.x + Int32(body.width) * 256 - 1) >> 8)
                let minY = Int(body.position.y >> 8)
                let maxY = Int((body.position.y + Int32(body.height) * 256 - 1) >> 8)
                for x in minX...maxX {
                    for y in minY...maxY {
                        moved.insert(CellPosition(x: x, y: y))
                    }
                }
                stillActive.append(body)
                continue
            }

            // Conservative advancement: sub-step to prevent tunneling
            // Max per-sub-step displacement in cells (Q8). Cap = 1 cell = 256 Q8.
            let maxDisplacement: Int32 = 256
            let dx = abs(body.velocity.x)
            let dy = abs(body.velocity.y)
            let maxStep = max(dx, dy)
            let steps = max(1, (maxStep + maxDisplacement - 1) / maxDisplacement)

            let stepV = FixedPoint(x: body.velocity.x / Int32(steps), y: body.velocity.y / Int32(steps))
            var currentPos = body.position

            for _ in 0..<steps {
                let candidatePos = FixedPoint(
                    x: currentPos.x &+ stepV.x,
                    y: currentPos.y &+ stepV.y
                )
                let candidateAABB = body.aabb(at: candidatePos)

                // Query blocking cells in candidate AABB
                var blockingCells: [(CellPosition, Material)] = []
                for x in candidateAABB.minX...candidateAABB.maxX {
                    for y in candidateAABB.minY...candidateAABB.maxY {
                        let cellPos = CellPosition(x: x, y: y)
                        // Check active chunks if provided
                        if let active = activeChunks {
                            let (chunkPos, _) = SimulationGrid.locate(cellPos)
                            if !active.contains(chunkPos) {
                                continue
                            }
                        }
                        let mat = material(at: cellPos)
                        if mat.blocksCharacter {
                            blockingCells.append((cellPos, mat))
                        }
                    }
                }

                if blockingCells.isEmpty {
                    currentPos = candidatePos
                    continue
                }

                // Collision detected - resolve by minimum translation vector
                // Prefer the axis of primary movement to correctly resolve floor/ceiling vs wall collisions
                let preferY = abs(stepV.y) > abs(stepV.x)
                var bestMTV: (axis: Axis, amount: Int) = (preferY ? .y : .x, Int.max)

                for (cellPos, _) in blockingCells {
                    let cellRect = CellRect(minX: cellPos.x, minY: cellPos.y, maxX: cellPos.x, maxY: cellPos.y)
                    let penetrationX = candidateAABB.penetrationX(with: cellRect)
                    let penetrationY = candidateAABB.penetrationY(with: cellRect)

                    if preferY {
                        // Prefer Y axis: check Y first, then X
                        if penetrationY > 0 && penetrationY <= bestMTV.amount {
                            bestMTV = (.y, penetrationY)
                        }
                        if penetrationX > 0 && penetrationX < bestMTV.amount {
                            bestMTV = (.x, penetrationX)
                        }
                    } else {
                        // Prefer X axis: check X first, then Y
                        if penetrationX > 0 && penetrationX <= bestMTV.amount {
                            bestMTV = (.x, penetrationX)
                        }
                        if penetrationY > 0 && penetrationY < bestMTV.amount {
                            bestMTV = (.y, penetrationY)
                        }
                    }
                }

                // Push out from candidatePos along minimum penetration axis (tie-break: x then y)
                // This places the body flush against the blocking cell
                // Position is the min coordinate of the AABB
                switch bestMTV.axis {
                case .x:
                    if stepV.x > 0 {
                        // Moving right, hit left side of block -> position at block.x - width
                        currentPos.x = (Int32(candidateAABB.minX) - Int32(bestMTV.amount)) << 8
                    } else {
                        // Moving left, hit right side of block -> position at block.x + 1
                        currentPos.x = (Int32(candidateAABB.minX) + Int32(bestMTV.amount)) << 8
                    }
                    // Apply restitution
                    let rest = Int32(body.restitution)
                    body.velocity.x = -((body.velocity.x * rest) >> 8)
                case .y:
                    if stepV.y > 0 {
                        // Moving up, hit bottom of block -> position at block.maxY + 1 - height
                        currentPos.y = (Int32(candidateAABB.minY) - Int32(bestMTV.amount)) << 8
                    } else {
                        // Moving down, hit top of block -> position at block.minY + 1
                        currentPos.y = (Int32(candidateAABB.minY) + Int32(bestMTV.amount)) << 8
                    }
                    let rest = Int32(body.restitution)
                    body.velocity.y = -((body.velocity.y * rest) >> 8)
                }

                // Check for sand displacement (yielding blocker)
                for (cellPos, material) in blockingCells where material == .sand {
                    let displaced = tryDisplaceSand(
                        at: cellPos,
                        bodyAABB: candidateAABB,
                        velocity: stepV,
                        tick: tick
                    )
                    if displaced {
                        // Sand moved, body can continue
                        continue
                    }
                    // Sand couldn't displace - treated as solid (already handled by MTV)
                }

                // Stop sub-stepping after first collision this tick
                break
            }

            body.position = currentPos
            // Mark all occupied cells as moved
            let minX = Int(body.position.x >> 8)
            let maxX = Int((body.position.x + Int32(body.width) * 256 - 1) >> 8)
            let minY = Int(body.position.y >> 8)
            let maxY = Int((body.position.y + Int32(body.height) * 256 - 1) >> 8)
            for x in minX...maxX {
                for y in minY...maxY {
                    moved.insert(CellPosition(x: x, y: y))
                }
            }

            // Check world bounds - remove if completely outside
            let bounds = Simulation.coordinateBounds
            let bodyMinX = Int(body.position.x >> 8)
            let bodyMaxX = Int((body.position.x + Int32(body.width) * 256 - 1) >> 8)
            let bodyMinY = Int(body.position.y >> 8)
            let bodyMaxY = Int((body.position.y + Int32(body.height) * 256 - 1) >> 8)
            if bodyMaxX < bounds.lowerBound || bodyMinX > bounds.upperBound || bodyMaxY < bounds.lowerBound || bodyMinY > bounds.upperBound {
                continue // despawn
            }

            stillActive.append(body)
        }

        rigidBodies = stillActive
        return [] // No flash cells for now
    }

    /// Attempts to displace sand at the given position using blastRoll for deterministic direction.
    /// Returns true if sand was successfully displaced.
    private mutating func tryDisplaceSand(
        at cellPos: CellPosition,
        bodyAABB: CellRect,
        velocity: FixedPoint,
        tick: UInt64
    ) -> Bool {
        // Determine displacement direction using blastRoll (no RNG consumption)
        // Salt: "rigidBody" in hex = 0x7269676964426f64
        let roll = blastRoll(at: cellPos, tick: tick, salt: 0x7269676964426f64)
        let direction = Int(roll % 4) // 0=left, 1=right, 2=up, 3=down

        let directions: [(dx: Int, dy: Int)] = [(-1, 0), (1, 0), (0, -1), (0, 1)]
        let (dx, dy) = directions[direction]

        let targetPos = CellPosition(x: cellPos.x + dx, y: cellPos.y + dy)

        // Check if target is empty and within bounds
        if isInBounds(targetPos) && material(at: targetPos) == .empty {
            // Displace sand - move it to target position
            set(.sand, at: targetPos)
            set(.empty, at: cellPos)
            return true
        }
        return false
    }

    private enum Axis {
        case x, y
    }

    private mutating func nextRandom() -> UInt64 {
        randomState = randomState &+ 0x9e3779b97f4a7c15
        var value = randomState
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        return value ^ (value >> 31)
    }
}

// MARK: - Explosion processing

extension Simulation {
    /// What the plan pass of `applyExplosion` decided for one cell of the blast disk.
    fileprivate enum BlastFate: UInt8 {
        /// No power reached the cell: it is left alone and not claimed for the tick.
        case unreached
        /// Power reached the cell but it stays as it is (claimed for the tick).
        case spared
        case destroyed
        /// A `solid` cell that turns to `sand`.
        case crumbled
    }

    /// One cell of the blast disk in `applyExplosion`'s plan.
    fileprivate struct BlastPlanCell {
        var fate: BlastFate = .unreached
        /// Power the cell takes out of the blast toward the cells behind it;
        /// `blastBlocked` stops it.
        var absorption = 0
    }

    /// Hash-derived deterministic roll for blast conversion.
    /// Uses position, tick, and a salt to avoid consuming the seeded random stream.
    private func blastRoll(at position: CellPosition, tick: UInt64, salt: UInt64) -> UInt64 {
        var value = UInt64(bitPattern: Int64(position.x))
        value = value &* 0x9e3779b97f4a7c15 &+ UInt64(bitPattern: Int64(position.y))
        value = value &* 0x9e3779b97f4a7c15 &+ tick
        value = value &* 0x9e3779b97f4a7c15 &+ salt
        value ^= value >> 30
        value = value &* 0xbf58476d1ce4e5b9
        value ^= value >> 27
        value = value &* 0x94d049bb133111eb
        value ^= value >> 31
        return value
    }

    /// Applies an explosion to the simulation grid.
    ///
    /// The blast covers the disk `dx*dx + dy*dy <= radius*radius` around
    /// `input.blastOrigin`. It runs in two passes over that disk.
    ///
    /// The plan pass only reads the grid. It visits the disk outward (rows of
    /// growing `|dy|`, then growing `|dx|`) and gives every cell the power that
    /// reaches it: `blastFalloffPower` of its squared distance, less what the
    /// cells strictly between the origin and it on the `blastLineMinor` line
    /// absorb. An indestructible cell on that line stops the power; any other
    /// cell that survives absorbs `blastAbsorptionPercent` percent of its
    /// hardness; a destroyed cell absorbs nothing. A reached destructible cell
    /// is destroyed when one hash-derived roll is below the reached power minus
    /// its hardness; a `solid` cell that is not destroyed but receives at least
    /// half its hardness crumbles to `sand`. An origin inside an indestructible
    /// cell reaches nothing.
    ///
    /// The apply pass writes the plan in global y-then-x order. Destroyed cells
    /// become empty, fire or steam (hot gas), may throw debris, heat flammable
    /// neighbours, and destroyed gunpowder enqueues a chained explosion
    /// (radius 3, power 100) processed after this pass. Crumbled cells only
    /// turn to sand. Destroyed and crumbled cells are claimed in
    /// `explodedCells` (no later blast in the pass changes them again); a
    /// spared cell is not claimed, so a later blast may still destroy it.
    /// Destroyed cells count toward `cellBudget`; once it is reached, the rest
    /// of the disk in y-then-x order is neither changed nor claimed.
    ///
    /// Damage, audio, the flash at the center and the rigid-body impulse use
    /// `input.center`.
    ///
    /// - Parameter input: The explosion parameters.
    /// - Parameter tick: Current tick for deterministic hash.
    /// - Returns: An `ExplosionResult` describing destroyed cells and flash.
    mutating func applyExplosion(input: ExplosionInput, tick: UInt64, explodedCells: inout Set<CellPosition>, blastCellCount: inout Int, cellBudget: Int = maxBlastCellsPerTick, activeChunks: ChunkRegion? = nil) -> ExplosionResult {
        var destroyed: [CellPosition] = []
        var blastFlash: Set<CellPosition> = []

        let center = input.center
        let radius = input.radius
        let power = input.power

        // Record damage event for this explosion regardless of destruction.
        let damageEvent = ExplosionDamageEvent(center: input.center, power: input.power, radius: input.radius,
                                               tick: tick, damageType: .explosive, owner: input.owner)
        explosionDamageEvents.append(damageEvent)

        // Emit audio event for explosion (non-blocking, host handles playback).
        audioPlayback?.play(.explosion(center: input.center, power: input.power, velocity: CellVelocity.zero, tick: tick))

        // Cells outside the world bounds, or outside the active region when one is
        // given, are never mutated by an explosion. Presentation-only flash may
        // still mark them, but writes are skipped.
        func canVisit(_ position: CellPosition) -> Bool {
            guard isInBounds(position) else { return false }
            guard let activeChunks else { return true }
            let (chunk, _) = SimulationGrid.locate(position)
            return activeChunks.contains(chunk)
        }

        // The blast always flashes at its origin, even when the center cell was
        // already consumed (e.g. gunpowder) before this pass runs.
        if canVisit(center) {
            blastFlash.insert(center)
        }

        // Thrown debris has a limit of its own and counts toward neither of these.
        // Of the explosion debris, only what flies this tick uses up the spawn
        // limit: waiting debris and debris held in a frozen or evicted chunk do not.
        var liveDebrisCount = 0
        var flyingDebrisCount = 0
        for particle in debris where particle.origin == .explosion {
            liveDebrisCount += 1
            if particle.lifetimeTicks > 0 && isOpenToDebris(particle.position.cell(), activeChunks: activeChunks) {
                flyingDebrisCount += 1
            }
        }

        let origin = input.blastOrigin
        let radiusSquared = radius * radius
        let side = 2 * radius + 1
        func planIndex(_ dx: Int, _ dy: Int) -> Int { (dy + radius) * side + (dx + radius) }

        // Plan pass: read-only on the grid. Visiting by growing |dy|, then |dx|
        // plans every cell strictly between the origin and a target before it.
        var plan = [BlastPlanCell](repeating: BlastPlanCell(), count: side * side)
        if isInBounds(origin) && material(at: origin).isIndestructible {
            plan[planIndex(0, 0)].fate = .spared
        } else {
            for ay in 0...radius {
                for ax in 0...radius {
                    let distanceSquared = ax * ax + ay * ay
                    guard distanceSquared <= radiusSquared else { continue }
                    let falloffPower = blastFalloffPower(power: power, radiusSquared: radiusSquared,
                                                         distanceSquared: distanceSquared)
                    let major = max(ax, ay)
                    let minor = min(ax, ay)
                    let xMajor = ax >= ay
                    for sy in stride(from: ay == 0 ? 1 : -1, through: 1, by: 2) {
                        for sx in stride(from: ax == 0 ? 1 : -1, through: 1, by: 2) {
                            var accumulated = 0
                            var blocked = false
                            for step in stride(from: 1, to: major, by: 1) {
                                let offset = blastLineMinor(step: step, major: major, minor: minor)
                                let ix = xMajor ? step : offset
                                let iy = xMajor ? offset : step
                                let absorption = plan[planIndex(sx * ix, sy * iy)].absorption
                                if absorption == blastBlocked {
                                    blocked = true
                                    break
                                }
                                accumulated += absorption
                            }
                            let received = blocked || accumulated >= falloffPower ? 0 : falloffPower - accumulated

                            let pos = CellPosition(x: origin.x + sx * ax, y: origin.y + sy * ay)
                            let cellMaterial = isInBounds(pos) ? material(at: pos) : .empty
                            let hardness = cellMaterial.hardness
                            let fate: BlastFate
                            if received <= 0 {
                                fate = .unreached
                            } else if !canVisit(pos) || explodedCells.contains(pos) || cellMaterial == .empty
                                        || cellMaterial.isIndestructible || hardness == 0 {
                                fate = .spared
                            } else {
                                let destroyChance = max(0, min(100, received - hardness))
                                if destroyChance > 0
                                    && Int(blastRoll(at: pos, tick: tick, salt: 0x517cc1b727220a95) % 100) < destroyChance {
                                    fate = .destroyed
                                } else if cellMaterial == .solid && 2 * received >= hardness {
                                    fate = .crumbled
                                } else {
                                    fate = .spared
                                }
                            }

                            let index = planIndex(sx * ax, sy * ay)
                            plan[index].fate = fate
                            if cellMaterial.isIndestructible {
                                plan[index].absorption = blastBlocked
                            } else if fate == .destroyed || hardness == 0 {
                                plan[index].absorption = 0
                            } else {
                                plan[index].absorption = hardness * blastAbsorptionPercent / 100
                            }
                        }
                    }
                }
            }
        }

        // Apply pass: global y-then-x iteration over the blast disk.
        for dy in -radius...radius {
            for dx in -radius...radius {
                guard dx * dx + dy * dy <= radiusSquared else { continue }

                let pos = CellPosition(x: origin.x + dx, y: origin.y + dy)
                guard canVisit(pos) else { continue }
                let fate = plan[planIndex(dx, dy)].fate
                // A spared cell is not claimed, so a later, stronger blast in the
                // same pass can still destroy or crumble it. Destroyed and
                // crumbled cells are claimed: each changes at most once per pass.
                // A cell past the cap is neither changed nor claimed.
                guard fate != .unreached, fate != .spared else { continue }
                guard blastCellCount < cellBudget else { continue } // Blast cell cap
                guard explodedCells.insert(pos).inserted else { continue }

                switch fate {
                case .unreached, .spared:
                    continue
                case .crumbled:
                    set(.sand, at: pos)
                    continue
                case .destroyed:
                    break
                }

                let cellMaterial = material(at: pos)

                // Determine conversion: fire or steam (hot gas) from the row's blast
                // chances and a second roll; fire wins when both hit.
                let conversionRoll = Int(blastRoll(at: pos, tick: tick, salt: 0x9a2e8b4f7c3d1a6e) % 100)
                let row = cellMaterial.properties
                let becomesFire = conversionRoll < Int(row.blastFireChance)
                let becomesSteam = conversionRoll < Int(row.blastSteamChance)

                let newMaterial: Material
                if becomesFire {
                    newMaterial = .fire
                } else if becomesSteam {
                    newMaterial = .steam
                } else {
                    newMaterial = .empty
                }

                // Destroy the cell (or convert).
                let newThermal: ThermalCellState?
                if newMaterial == .fire {
                    newThermal = FireBehavior.explosionFireThermalState
                } else if newMaterial == .steam {
                    newThermal = SteamBehavior.explosionSteamThermalState
                } else {
                    newThermal = nil
                }
                set(newMaterial, at: pos, thermal: newThermal)
                destroyed.append(pos)
                blastFlash.insert(pos)
                blastCellCount += 1

                // Spawn debris when cell is destroyed to .empty (not fire/steam conversion).
                if newMaterial == .empty {
                    let roll = blastRoll(at: pos, tick: tick, salt: debrisSpawnSalt)
                    if roll % 100 < debrisSpawnChance && flyingDebrisCount < maxDebrisPerExplosion
                        && liveDebrisCount < maxLiveDebris {
                        let dx = pos.x - origin.x
                        let dy = pos.y - origin.y
                        let distance = max(abs(dx), abs(dy))
                        let speedQ8: Int32
                        if distance == 0 {
                            speedQ8 = 0
                        } else {
                            let raw = (power * 128) / max(1, distance)
                            speedQ8 = Int32(min(max(raw, 128), 512))
                        }
                        let vx: Int32 = distance == 0 ? 0 : (Int32(dx) * speedQ8 + Int32(distance) / 2) / Int32(distance)
                        let vy: Int32 = distance == 0 ? 0 : (Int32(dy) * speedQ8 + Int32(distance) / 2) / Int32(distance)
                        let particle = DebrisParticle(
                            id: nextDebrisId,
                            material: cellMaterial,
                            position: FixedPoint.fromCells(x: pos.x, y: pos.y),
                            velocity: FixedPoint(x: vx, y: vy),
                            gravityFactor: debrisGravityFactor,
                            lifetimeTicks: debrisLifetimeTicks
                        )
                        nextDebrisId &+= 1
                        debris.append(particle)
                        liveDebrisCount += 1
                        flyingDebrisCount += 1
                    }
                }

                // Heat flammable neighbors (8-connected).
                let neighbors8 = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
                for (ndx, ndy) in neighbors8 {
                    let npos = CellPosition(x: pos.x + ndx, y: pos.y + ndy)
                    guard canVisit(npos) else { continue }
                    let nmat = material(at: npos)
                    let behavior = MaterialBehavior.forMaterial(nmat)
                    if let threshold = behavior.ignitionThreshold, threshold > 0 {
                        // Heating amount scales with power and distance (falloff with Chebyshev distance from blast origin)
                        let distFromOrigin = max(abs(npos.x - origin.x), abs(npos.y - origin.y))
                        let falloff = max(1, radius + 1 - distFromOrigin)
                        let heatAmount = min(Int(UInt16.max), max(0, (power / 2) * falloff))
                        let currentThermal = thermalUnchecked(at: npos)
                        let heatedThermal = behavior.heated(currentThermal, energy: heatAmount * ContactHeat.unit)
                        if heatedThermal != currentThermal {
                            set(nmat, at: npos, thermal: heatedThermal)
                        }
                    }
                }

                // Gunpowder chains: enqueue a chained explosion at this cell.
                if cellMaterial == .gunpowder {
                    pendingExplosions.append(ExplosionInput(
                        center: pos,
                        radius: 3,
                        power: 100
                    ))
                }
            }
        }

        // Apply explosion impulse to rigid bodies intersecting blast radius
        if !rigidBodies.isEmpty {
            let centerX = Int32(center.x)
            let centerY = Int32(center.y)
            for i in 0..<rigidBodies.count {
                var body = rigidBodies[i]
                let bodyMinX = body.position.x >> 8
                let bodyMaxX = (body.position.x + Int32(body.width) * 256 - 1) >> 8
                let bodyMinY = body.position.y >> 8
                let bodyMaxY = (body.position.y + Int32(body.height) * 256 - 1) >> 8

                // Chebyshev distance from blast center to expanded body AABB
                let dxMin = bodyMinX - centerX
                let dxMax = bodyMaxX - centerX
                let dyMin = bodyMinY - centerY
                let dyMax = bodyMaxY - centerY
                let distX = max(abs(dxMin), abs(dxMax))
                let distY = max(abs(dyMin), abs(dyMax))
                let dist = max(distX, distY)

                if dist <= radius {
                    // Compute impulse at body center of mass
                    let comX = body.position.x + (Int32(body.width) << 7)
                    let comY = body.position.y + (Int32(body.height) << 7)
                    let dx = comX - FixedPoint.fromCells(x: Int(centerX), y: Int(centerY)).x
                    let dy = comY - FixedPoint.fromCells(x: Int(centerX), y: Int(centerY)).y
                    let cellDist = max(abs(dx >> 8), abs(dy >> 8))
                    let denom = max(1, cellDist)

                    // Falloff: power * 256 / dist (Q8)
                    let magnitude = (Int32(power) * 256) / denom
                    let ix = (dx * magnitude + Int32(denom) / 2) / Int32(denom)
                    let iy = (dy * magnitude + Int32(denom) / 2) / Int32(denom)
                    let impulse = FixedPoint(x: ix, y: iy)

                    body.velocity = body.velocity &+ impulse
                    rigidBodies[i] = body
                }
            }
        }

        return ExplosionResult(destroyed: destroyed, blastFlash: Array(blastFlash))
    }

    /// Processes all pending chained explosions up to `maxChainDepth`.
    /// Returns the combined blast flash cells from all explosions in this pass.
    mutating func processPendingExplosions(tick: UInt64, explodedCells: inout Set<CellPosition>, blastCellCount: inout Int, activeChunks: ChunkRegion? = nil) -> [CellPosition] {
        var flash: Set<CellPosition> = []
        var processedCenters: [CellPosition]? = nil
        let (flashCells, _) = drainPendingExplosions(
            tick: tick,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount,
            activeChunks: activeChunks,
            processedCenters: &processedCenters
        )
        flash.formUnion(flashCells)
        return Array(flash).sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    /// Drains up to `maxDepth` explosions from `pendingExplosions` using a persistent head cursor (O(1) per pop).
    /// Advances `explosionQueueHead` by the number of processed explosions. Chained explosions appended
    /// during the drain are seen by subsequent iterations (FIFO with chained entries).
    /// Returns (flashCells: [CellPosition], processedCount: Int, processedCenters: [CellPosition]?).
    /// Flash cells are returned as a flat array in processing order (preserves per-explosion order and duplicates within an explosion).
    /// `processedCenters` is non-nil only when the caller requests it (test-only); production call sites pass nil to avoid allocation.
    private mutating func drainPendingExplosions(
        tick: UInt64,
        explodedCells: inout Set<CellPosition>,
        blastCellCount: inout Int,
        activeChunks: ChunkRegion? = nil,
        maxDepth: Int = maxChainDepth,
        processedCenters: inout [CellPosition]?
    ) -> (flashCells: [CellPosition], processedCount: Int) {
        var depth = 0
        var flashCells: [CellPosition] = []
        while explosionQueueHead < pendingExplosions.count && depth < maxDepth {
            let input = pendingExplosions[explosionQueueHead]
            if processedCenters != nil {
                processedCenters!.append(input.center)
            }
            explosionQueueHead += 1
            let result = applyExplosion(
                input: input, tick: tick,
                explodedCells: &explodedCells,
                blastCellCount: &blastCellCount,
                activeChunks: activeChunks
            )
            flashCells.append(contentsOf: result.blastFlash)
            depth += 1
        }
        // Clear all processed and leftover entries, preserve capacity
        pendingExplosions.removeAll(keepingCapacity: true)
        explosionQueueHead = 0
        return (flashCells, depth)
    }

    /// Test-only: drains the explosion queue and returns per-explosion centers in processing order (unsorted).
    /// Used by unit tests to verify FIFO order and depth cap. Delegates to the production drain helper.
    mutating func drainPendingExplosionsForTest(
        tick: UInt64,
        explodedCells: inout Set<CellPosition>,
        blastCellCount: inout Int,
        activeChunks: ChunkRegion? = nil,
        maxDepth: Int = maxChainDepth
    ) -> (flashCells: [CellPosition], processedCount: Int, processedCenters: [CellPosition]) {
        var centers: [CellPosition]? = []
        let (flashCells, processedCount) = drainPendingExplosions(
            tick: tick,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount,
            activeChunks: activeChunks,
            maxDepth: maxDepth,
            processedCenters: &centers
        )
        return (flashCells, processedCount, centers ?? [])
    }


}


// MARK: - Phased material pass

extension Simulation {
    /// Runs the material pass as four checkerboard phases of tiles
    /// (`SimulationSchedule.phased(workers:)`).
    ///
    /// Sources are fixed at tick start: live chunks in the active region with
    /// acting cells or a dirty rect, in (y, x) order; chunks created during the
    /// pass become sources next tick. Before each phase the owner builds that
    /// phase's units and the table entries they can reach; workers then run the
    /// units, and the owner merges their accumulators into chunk metadata. After
    /// the last phase it commits provisional chunks, deallocates emptied ones,
    /// advances the random state by one step and clears the table, so the
    /// explosion, projectile, debris and rigid-body passes run unchanged.
    private mutating func advancePhasedMaterialPass(workerCount: Int, activeChunks: ChunkRegion?,
                                                    nextTick: UInt64, collectsContacts: Bool,
                                                    characterBucket: ContactBucket?) {
        let scratch = phasedScratchForAdvance(workerCount: workerCount)
        let table = scratch.table
        var diagnostics = PhasedChunkTable.Diagnostics()
        var threads = scratch.threads
        scratch.threads = []
        for worker in scratch.workers {
            worker.resetReachAudit()
        }

        var sources = scratch.sources
        scratch.sources = []
        for slot in allocatedSlots {
            guard let contents = chunks[slot], contents.actingCellCount > 0 || contents.dirtyRect != nil else {
                continue
            }
            let position = ChunkPosition(x: worldRect.x.lowerBound + slot % worldRect.width,
                                         y: worldRect.y.lowerBound + slot / worldRect.width)
            guard activeChunks?.contains(position) ?? true else { continue }
            sources.append((position, contents, contents.actingCellCount > 0, contents.dirtyRect))
        }
        for (position, contents) in overflowChunks
        where (contents.actingCellCount > 0 || contents.dirtyRect != nil) && (activeChunks?.contains(position) ?? true) {
            sources.append((position, contents, contents.actingCellCount > 0, contents.dirtyRect))
        }
        sources.sort { ordered($0.position, $1.position) }

        let tickRandomState = randomState
        var sourcePositions = scratch.sourcePositions
        scratch.sourcePositions = []
        for source in sources {
            sourcePositions.append(source.position)
        }
        table.begin(sources: sourcePositions)
        sourcePositions.removeAll(keepingCapacity: true)
        scratch.sourcePositions = sourcePositions
        var sourceEntries = scratch.sourceEntries
        scratch.sourceEntries = []
        for source in sources {
            sourceEntries.append(table.addExisting(source.chunk, at: source.position, writable: true))
        }

        for phase in 0..<PhasedChunkTable.phaseCount {
            buildPhasedUnits(phase: phase, sources: sources, sourceEntries: sourceEntries,
                             table: table, activeChunks: activeChunks)
            diagnostics.unitsPerPhase[phase] = table.units.count
            guard !table.units.isEmpty else { continue }
            table.resolveNeighbourhoods()
            tickPassHook?(.materialSetup)
            runPhasedWorkers(scratch, phase: phase, tick: nextTick, randomState: tickRandomState,
                             activeChunks: activeChunks, collectsContacts: collectsContacts,
                             characterBucket: characterBucket)
            tickPassHook?(.materialWorkers)
            for worker in scratch.workers where worker.processedUnitCount > 0 {
                threads.insert(worker.threadID)
            }
            mergePhasedWorkers(scratch, nextTick: nextTick)
            tickPassHook?(.materialMerge)
        }
        // Setup of phases without units, reported even when no phase had any.
        tickPassHook?(.materialSetup)
        // Before the commit, so the scratch never keeps a chunk alive.
        sources.removeAll(keepingCapacity: true)
        scratch.sources = sources
        sourceEntries.removeAll(keepingCapacity: true)
        scratch.sourceEntries = sourceEntries

        diagnostics.provisionalEntryCount = commitPhasedTable(table)
        _ = nextRandom()
        diagnostics.threadCount = threads.count
        threads.removeAll(keepingCapacity: true)
        scratch.threads = threads
        for worker in scratch.workers {
            diagnostics.maxObservedReach = max(diagnostics.maxObservedReach, worker.maxObservedReach)
        }
        scratch.diagnostics = diagnostics
        tickPassHook?(.tableCommit)
    }

    /// The scratch box for a phased advance: reused while this simulation owns
    /// it alone, replaced when a copy of this simulation shares it.
    private mutating func phasedScratchForAdvance(workerCount: Int) -> PhasedScratch {
        if !isKnownUniquelyReferenced(&phasedScratch) || phasedScratch?.workers.count != workerCount {
            phasedScratch = PhasedScratch(workerCount: workerCount)
        }
        return phasedScratch!
    }

    /// Fills `table.units` with this phase's tiles that have work, in
    /// (tileY, tileX) order, and adds every chunk those units can reach.
    private func buildPhasedUnits(phase: Int, sources: [PhasedSource], sourceEntries: [Int],
                                  table: PhasedChunkTable, activeChunks: ChunkRegion?) {
        let tileSize = PhasedChunkTable.tileSize
        let tilesPerSide = PhasedChunkTable.tilesPerChunkSide
        let width = Self.chunkWidth
        table.units.removeAll(keepingCapacity: true)
        for (sourceIndex, source) in sources.enumerated() {
            let entry = sourceEntries[sourceIndex]
            for tileRow in 0..<tilesPerSide {
                for tileColumn in 0..<tilesPerSide {
                    let tileX = source.position.x * tilesPerSide + tileColumn
                    let tileY = source.position.y * tilesPerSide + tileRow
                    guard PhasedChunkTable.colour(tileX: tileX, tileY: tileY) == phase else { continue }
                    let tileMinX = tileColumn * tileSize
                    let tileMinY = tileRow * tileSize
                    var minX = tileMinX, maxX = tileMinX + tileSize - 1
                    var minY = tileMinY, maxY = tileMinY + tileSize - 1
                    if source.isActing {
                        // Acting bits of the tile's rows at phase start.
                        let columns = (tileSize == UInt64.bitWidth ? UInt64.max : (UInt64(1) << UInt64(tileSize)) - 1)
                            << UInt64(tileMinX)
                        var occupiedColumns: UInt64 = 0
                        var firstRow = Int.max, lastRow = Int.min
                        for row in tileMinY..<(tileMinY + tileSize) {
                            let bits = table.actingRows[entry * width + row] & columns
                            guard bits != 0 else { continue }
                            occupiedColumns |= bits
                            firstRow = min(firstRow, row)
                            lastRow = max(lastRow, row)
                        }
                        guard occupiedColumns != 0 else { continue }
                        minX = occupiedColumns.trailingZeroBitCount
                        maxX = UInt64.bitWidth - 1 - occupiedColumns.leadingZeroBitCount
                        minY = firstRow
                        maxY = lastRow
                    } else {
                        guard let rect = source.dirtyRect else { continue }
                        minX = max(minX, rect.minX)
                        maxX = min(maxX, rect.maxX)
                        minY = max(minY, rect.minY)
                        maxY = min(maxY, rect.maxY)
                        guard minX <= maxX, minY <= maxY else { continue }
                    }
                    table.units.append(PhasedChunkTable.Unit(
                        ordinal: 0, sourceEntry: entry, chunk: source.position, isActing: source.isActing,
                        minX: minX, maxX: maxX, minY: minY, maxY: maxY, tileX: tileX, tileY: tileY
                    ))
                }
            }
        }
        table.units.sort { ($0.tileY, $0.tileX) < ($1.tileY, $1.tileX) }
        for index in table.units.indices {
            table.units[index].ordinal = index
        }

        // Every chunk within the reach of a unit's cells gets an entry.
        let reach = PhasedChunkTable.maximumReach
        for unit in table.units {
            let lowX = unit.minX - reach < 0 ? -1 : 0
            let highX = unit.maxX + reach > width - 1 ? 1 : 0
            let lowY = unit.minY - reach < 0 ? -1 : 0
            let highY = unit.maxY + reach > width - 1 ? 1 : 0
            for dy in lowY...highY {
                for dx in lowX...highX where dx != 0 || dy != 0 {
                    ensurePhasedEntry(at: ChunkPosition(x: unit.chunk.x + dx, y: unit.chunk.y + dy),
                                      table: table, activeChunks: activeChunks)
                }
            }
        }
    }

    /// Adds the entry for `position` unless it exists: writable inside the
    /// active region, read-only outside it, provisional for a missing chunk
    /// inside the active region and the coordinate bounds. A missing chunk
    /// outside them gets no entry, and reads there see empty cells.
    private func ensurePhasedEntry(at position: ChunkPosition, table: PhasedChunkTable,
                                   activeChunks: ChunkRegion?) {
        guard table.index(of: position) == nil else { return }
        let isActive = activeChunks?.contains(position) ?? true
        if let existing = chunk(at: position) {
            table.addExisting(existing, at: position, writable: isActive)
        } else if isActive && Self.chunkIntersectsCoordinateBounds(position) {
            table.addProvisional(at: position, tileAmbients: ambientField.tileAmbients(of: position))
        }
    }

    private static func chunkIntersectsCoordinateBounds(_ position: ChunkPosition) -> Bool {
        let minX = position.x * chunkWidth
        let minY = position.y * chunkWidth
        return minX + chunkWidth - 1 >= coordinateBounds.lowerBound && minX <= coordinateBounds.upperBound
            && minY + chunkWidth - 1 >= coordinateBounds.lowerBound && minY <= coordinateBounds.upperBound
    }

    /// Runs the current units on the workers: inline for one worker, else one
    /// `concurrentPerform` iteration per worker claiming units from the cursor.
    /// The call returning orders every worker write before the merge.
    private func runPhasedWorkers(_ scratch: PhasedScratch, phase: Int, tick: UInt64, randomState: UInt64,
                                  activeChunks: ChunkRegion?, collectsContacts: Bool,
                                  characterBucket: ContactBucket?) {
        let table = scratch.table
        for worker in scratch.workers {
            worker.prepare(entryCount: table.entries.count)
        }
        scratch.cursor.next.store(0, ordering: .relaxed)
        let auditsReach = auditsPhasedReach
        table.entries.withUnsafeBufferPointer { entries in
            table.actingRows.withUnsafeBufferPointer { actingRows in
                table.units.withUnsafeBufferPointer { units in
                    table.neighbourhoods.withUnsafeBufferPointer { neighbourhoods in
                        let context = PhasedWorker.PhaseContext(
                            entries: entries.baseAddress!,
                            actingRows: actingRows.baseAddress!,
                            units: units.baseAddress!,
                            unitCount: units.count,
                            neighbourhoods: neighbourhoods.baseAddress!,
                            tick: tick,
                            randomState: randomState,
                            activeChunks: activeChunks,
                            exchangesWithAmbient: exchangesWithAmbient,
                            auditsReach: auditsReach,
                            phase: phase,
                            collectsContacts: collectsContacts,
                            characterBucket: characterBucket,
                            fireCadence: fireCadence
                        )
                        if scratch.workers.count == 1 {
                            scratch.workers[0].runPhase(context, cursor: scratch.cursor)
                        } else {
                            let job = PhasedWorker.PhaseJob(workers: scratch.workers, context: context,
                                                            cursor: scratch.cursor)
                            DispatchQueue.concurrentPerform(iterations: scratch.workers.count) { iteration in
                                job.run(iteration: iteration)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Applies the workers' accumulators to chunk metadata in entry order:
    /// occupancy, acting rows rebuilt from the cells, touch stamps, dirty rects
    /// and edge wakes from each entry's merged delta rect, then the phase's
    /// explosions in (unit, sequence) order, then every worker's contact
    /// candidates folded into the tick buffer and its splash buffers appended to
    /// the tick's, then every worker's liquid-flow sums added to the tick's
    /// recorder and its phase changes to the running counts. Provisional chunks
    /// join the dirty set only when they are committed.
    private mutating func mergePhasedWorkers(_ scratch: PhasedScratch, nextTick: UInt64) {
        let table = scratch.table
        let workers = scratch.workers
        let width = Self.chunkWidth
        var touched = scratch.touched
        scratch.touched = []
        for worker in workers {
            touched.append(contentsOf: worker.touchedEntries)
        }
        touched.sort()
        var previous = -1
        for entryIndex in touched where entryIndex != previous {
            previous = entryIndex
            var occupiedDelta = 0
            var rows: UInt64 = 0
            var warmTileRows = WarmTileRows()
            var delta = ChunkRect(minX: width, maxX: -1, minY: width, maxY: -1)
            var anyCellChanged = false
            for worker in workers {
                let accumulator = worker.accumulators[entryIndex]
                guard accumulator.touched else { continue }
                occupiedDelta += accumulator.occupiedDelta
                rows |= accumulator.touchedRows
                warmTileRows.formUnion(accumulator.warmTileRows)
                delta.minX = min(delta.minX, accumulator.minX)
                delta.maxX = max(delta.maxX, accumulator.maxX)
                delta.minY = min(delta.minY, accumulator.minY)
                delta.maxY = max(delta.maxY, accumulator.maxY)
                anyCellChanged = anyCellChanged || accumulator.anyCellChanged
            }
            let chunk = table.chunks[entryIndex]
            let entry = table.entries[entryIndex]
            chunk.occupiedCount += occupiedDelta
            chunk.warmTileRows.formUnion(warmTileRows)
            while rows != 0 {
                let row = rows.trailingZeroBitCount
                rows &= rows &- 1
                let cells = entry.cells + row * width
                var word: UInt64 = 0
                for x in 0..<width {
                    word |= table.actingBit[Int(cells[x].rawValue)] << UInt64(x)
                }
                chunk.actingCellCount += word.nonzeroBitCount - chunk.actingRows[row].nonzeroBitCount
                chunk.actingRows[row] = word
                table.actingRows[entryIndex * width + row] = word
            }
            chunk.lastTouchedTick = nextTick
            chunk.dirtyRect = Self.union(chunk.dirtyRect, delta)
            if entry.access != .provisional && anyCellChanged {
                insertDirty(chunk, at: entry.position)
            }
            wakePhasedEdgeNeighbours(of: entry.position, delta: delta, table: table)
        }
        touched.removeAll(keepingCapacity: true)
        scratch.touched = touched

        var explosions: [PhasedWorker.PendingExplosion] = []
        for worker in workers {
            explosions.append(contentsOf: worker.explosions)
        }
        explosions.sort { ($0.unitOrdinal, $0.sequence) < ($1.unitOrdinal, $1.sequence) }
        pendingExplosions.append(contentsOf: explosions.map(\.input))
        for worker in workers {
            MaterialContact.fold(worker.contacts, into: &contactCandidates)
            splashCandidates.append(contentsOf: worker.splashCandidates)
            inPlaceStops.formUnion(worker.inPlaceStops)
        }
        for worker in workers {
            for entryIndex in worker.flowTouchedEntries {
                flowRecorder.add(worker.flowSums[entryIndex], at: table.entries[entryIndex].position)
            }
        }
        for worker in workers {
            phaseChangeCounts.add(worker.phaseChangeCounts)
            worker.reset()
        }
    }

    /// Edge wake from a merged delta rect: each edge or corner the rect touches
    /// wakes the adjacent strip of the neighbour across it, grown by one and
    /// clamped, without cascading further or publishing the neighbour.
    private func wakePhasedEdgeNeighbours(of position: ChunkPosition, delta: ChunkRect,
                                          table: PhasedChunkTable) {
        let last = Self.chunkWidth - 1
        let touchesLeft = delta.minX == 0
        let touchesRight = delta.maxX == last
        let touchesBottom = delta.minY == 0
        let touchesTop = delta.maxY == last
        let rows = (max(delta.minY - 1, 0), min(delta.maxY + 1, last))
        let columns = (max(delta.minX - 1, 0), min(delta.maxX + 1, last))
        func wake(_ dx: Int, _ dy: Int, _ rect: ChunkRect) {
            wakePhasedNeighbour(at: ChunkPosition(x: position.x + dx, y: position.y + dy), rect: rect, table: table)
        }
        if touchesLeft {
            wake(-1, 0, ChunkRect(minX: last - 1, maxX: last, minY: rows.0, maxY: rows.1))
        }
        if touchesRight {
            wake(1, 0, ChunkRect(minX: 0, maxX: 1, minY: rows.0, maxY: rows.1))
        }
        if touchesBottom {
            wake(0, -1, ChunkRect(minX: columns.0, maxX: columns.1, minY: last - 1, maxY: last))
        }
        if touchesTop {
            wake(0, 1, ChunkRect(minX: columns.0, maxX: columns.1, minY: 0, maxY: 1))
        }
        if touchesLeft && touchesBottom {
            wake(-1, -1, ChunkRect(minX: last - 1, maxX: last, minY: last - 1, maxY: last))
        }
        if touchesRight && touchesBottom {
            wake(1, -1, ChunkRect(minX: 0, maxX: 1, minY: last - 1, maxY: last))
        }
        if touchesLeft && touchesTop {
            wake(-1, 1, ChunkRect(minX: last - 1, maxX: last, minY: 0, maxY: 1))
        }
        if touchesRight && touchesTop {
            wake(1, 1, ChunkRect(minX: 0, maxX: 1, minY: 0, maxY: 1))
        }
    }

    /// Wakes `rect` of the chunk at `position`, found in the table first, then
    /// in storage; skipped when neither has it. The neighbour's cells did not
    /// change, so it is not published as dirty.
    private func wakePhasedNeighbour(at position: ChunkPosition, rect: ChunkRect,
                                     table: PhasedChunkTable) {
        let neighbour: SimulationChunk
        if let index = table.index(of: position) {
            neighbour = table.chunks[index]
        } else if let existing = chunk(at: position) {
            neighbour = existing
        } else {
            return
        }
        neighbour.dirtyRect = Self.union(neighbour.dirtyRect, rect)
    }

    private static func union(_ rect: ChunkRect?, _ other: ChunkRect) -> ChunkRect {
        guard let rect else { return other }
        return ChunkRect(minX: min(rect.minX, other.minX), maxX: max(rect.maxX, other.maxX),
                         minY: min(rect.minY, other.minY), maxY: max(rect.maxY, other.maxY))
    }

    /// Ends the phased pass: provisional chunks with occupied cells join the
    /// storage and the dirty set (keeping this tick's touch stamp), empty ones
    /// return to the pool without a removed report, and writable chunks the
    /// pass emptied are deallocated. Clears the table before any array is
    /// written again. Returns the number of provisional entries.
    private mutating func commitPhasedTable(_ table: PhasedChunkTable) -> Int {
        var provisionalEntryCount = 0
        var emptyProvisionalChunks: [SimulationChunk] = []
        for (index, entry) in table.entries.enumerated() {
            let chunk = table.chunks[index]
            assert(entry.writableCells == nil || (
                chunk.cells.sharedReadBaseAddress() == entry.cells
                    && chunk.thermalStates.sharedReadBaseAddress() == entry.thermalStates
                    && chunk.velocityYQ8.sharedReadBaseAddress() == entry.velocityYQ8
                    && chunk.travelRemainderQ8.sharedReadBaseAddress() == entry.travelRemainderQ8
            ), "phased chunk arrays moved while the table was live")
            if entry.access != .readOnly {
                // `tick` still names the last completed tick here.
                chunk.phasedWritableTick = tick &+ 1
            }
            switch entry.access {
            case .provisional:
                provisionalEntryCount += 1
                guard chunk.occupiedCount > 0 else {
                    emptyProvisionalChunks.append(chunk)
                    continue
                }
                precondition(self.chunk(at: entry.position) == nil, "provisional chunk position already allocated")
                if let slot = slot(for: entry.position) {
                    chunks[slot] = chunk
                    allocatedSlots.insert(slot)
                } else {
                    overflowChunks[entry.position] = chunk
                }
                insertDirty(chunk, at: entry.position)
            case .writable:
                if chunk.occupiedCount == 0 {
                    deallocateChunk(at: entry.position)
                }
            case .readOnly:
                break
            }
        }
        table.clear()
        for chunk in emptyProvisionalChunks {
            table.recycle(chunk)
        }
        return provisionalEntryCount
    }
}

// MARK: - Streamed world residency

/// The residency gate used by `StreamedWorld`. A residency-gated simulation
/// allocates chunks only at resident positions (writes elsewhere are dropped),
/// installs and removes whole chunks between ticks, flags chunks written from
/// outside the material pass, requires a fully resident active region on every
/// advance, and rejects saving and loading. An ungated simulation behaves
/// exactly as without this extension.
extension Simulation {
    /// A residency-gated simulation over `worldRect` on the phased schedule
    /// with `workers` workers, with nothing resident.
    /// - Throws: `SimulationError.invalidWorkerCount` unless
    ///   `1...SimulationSchedule.maximumWorkerCount` contains `workers`.
    init(seed: UInt64, streamingWorldRect worldRect: ChunkRegion, workers: Int) throws {
        self.init(seed: seed, worldRect: worldRect, schedule: try .phased(workers: workers))
        streamedResidency = StreamedResidency(worldRect: worldRect)
    }

    /// A residency-gated simulation restored from a streamed run save: the
    /// phased schedule on `workers` workers, nothing resident or queued yet,
    /// `tick` completed ticks and the random state `randomState`. The caller
    /// installs the resident chunks and queues the commands and brush work.
    /// - Throws: `SimulationError.invalidWorkerCount` unless
    ///   `1...SimulationSchedule.maximumWorkerCount` contains `workers`.
    init(restoringStreamedSeed seed: UInt64, worldRect: ChunkRegion, workers: Int, tick: UInt64,
         randomState: UInt64) throws {
        try self.init(seed: seed, streamingWorldRect: worldRect, workers: workers)
        self.tick = tick
        self.randomState = randomState
    }

    var isResidencyGated: Bool { streamedResidency != nil }

    var residentChunks: Set<ChunkPosition> { streamedResidency?.resident ?? [] }

    /// Chunks holding at least one non-empty cell.
    var allocatedChunkCount: Int { allocatedSlots.count + overflowChunks.count }

    func isResident(_ position: ChunkPosition) -> Bool {
        streamedResidency?.resident.contains(position) ?? false
    }

    /// True when an external write touched the resident chunk since it was
    /// installed, or it was installed as externally modified.
    func isExternallyModified(_ position: ChunkPosition) -> Bool {
        streamedResidency?.externallyWritten.contains(position) ?? false
    }

    /// What `removeResidentChunk` took out: the chunk's content (sharing its
    /// buffers; nil when it held no cells) and its external-write flag.
    struct RemovedChunk: Equatable {
        let position: ChunkPosition
        let content: ChunkSnapshot?
        let externallyModified: Bool
    }

    /// Makes `content.position` resident between ticks and stores its cells
    /// (nothing is allocated for all-empty content). The chunk is published
    /// as dirty this tick. Draws no random numbers and is not a write.
    mutating func installResidentChunk(_ content: ChunkSnapshot, externallyModified: Bool) throws {
        let position = content.position
        guard streamedResidency != nil else { throw StreamedWorldError.notResidencyGated }
        guard streamedResidency!.worldRect.contains(position) else {
            throw StreamedWorldError.chunkOutsideWorld(position)
        }
        guard !streamedResidency!.resident.contains(position) else {
            throw StreamedWorldError.chunkAlreadyResident(position)
        }
        let chunk = try StreamedResidency.validatedChunk(from: content,
                                                         tileAmbients: ambientField.tileAmbients(of: position))
        streamedResidency!.markResident(position, externallyModified: externallyModified)
        guard let chunk, let slot = slot(for: position) else { return }
        chunks[slot] = chunk
        allocatedSlots.insert(slot)
        insertDirty(chunk, at: position)
    }

    /// Takes the chunk at `position` out of residency between ticks. An
    /// allocated chunk is deallocated through the removed-chunk path, so the
    /// tick publishes it as removed.
    mutating func removeResidentChunk(at position: ChunkPosition) throws -> RemovedChunk {
        guard streamedResidency != nil else { throw StreamedWorldError.notResidencyGated }
        guard streamedResidency!.worldRect.contains(position) else {
            throw StreamedWorldError.chunkOutsideWorld(position)
        }
        guard streamedResidency!.resident.contains(position) else {
            throw StreamedWorldError.chunkNotResident(position)
        }
        let content = residentChunkContent(at: position)
        if content != nil {
            deallocateChunk(at: position)
        }
        if chunkFlows[position] != nil {
            publishChunkFlows(sortedChunkFlows.filter { $0.position != position })
        }
        let externallyModified = streamedResidency!.markEvicted(position)
        return RemovedChunk(position: position, content: content, externallyModified: externallyModified)
    }

    /// The content of the chunk at `position`, sharing its buffers; nil when
    /// no chunk is allocated there (all cells empty).
    func residentChunkContent(at position: ChunkPosition) -> ChunkSnapshot? {
        guard let live = chunk(at: position) else { return nil }
        return ChunkSnapshot(position: position, cells: live.cells, thermalStates: live.thermalStates,
                             velocityYQ8: live.velocityYQ8, travelRemainderQ8: live.travelRemainderQ8)
    }

    /// Acting cells of the allocated chunks in `region`, or of all chunks
    /// when nil. O(allocated chunks).
    func actingCellCount(in region: ChunkRegion?) -> Int {
        var count = 0
        for slot in allocatedSlots {
            let position = ChunkPosition(x: worldRect.x.lowerBound + slot % worldRect.width,
                                         y: worldRect.y.lowerBound + slot / worldRect.width)
            guard region?.contains(position) ?? true, let chunk = chunks[slot] else { continue }
            count += chunk.actingCellCount
        }
        for (position, chunk) in overflowChunks where region?.contains(position) ?? true {
            count += chunk.actingCellCount
        }
        return count
    }

    // Test-facing, read-only, non-draining views.

    var currentRandomState: UInt64 { randomState }

    var currentDirtyChunks: Set<ChunkPosition> { dirtyChunks }

    var currentRemovedChunks: Set<ChunkPosition> { removedChunksThisTick }

    /// The wake rect of the chunk at `position`; nil when it is asleep or not
    /// allocated.
    func currentDirtyRect(at position: ChunkPosition) -> ChunkRect? { chunk(at: position)?.dirtyRect }

    /// The warm-row bits of the chunk at `position`; nil when it is not allocated.
    func warmTileRows(at position: ChunkPosition) -> WarmTileRows? { chunk(at: position)?.warmTileRows }

    /// Test-only: replaces the warm-row bits, which no rule does outside a write
    /// or a scan.
    mutating func setWarmTileRowsForTesting(_ rows: WarmTileRows, at position: ChunkPosition) {
        chunkMutating(at: position, create: false)?.warmTileRows = rows
    }

    /// Rebuilds the allocated-slot index from the chunk table and compares;
    /// true when equal.
    func verifyAllocatedIndex() -> Bool {
        Set(chunks.indices.filter { chunks[$0] != nil }) == allocatedSlots
    }

    /// Whether `position` may receive a new chunk: always when ungated,
    /// only at resident positions when gated.
    private func admitsAllocation(at position: ChunkPosition) -> Bool {
        streamedResidency?.resident.contains(position) ?? true
    }

    /// A gated advance needs an active region whose every chunk is resident;
    /// checked before the tick changes anything.
    private func validateResidentActiveRegion(_ activeChunks: ChunkRegion?) throws {
        guard let residency = streamedResidency else { return }
        guard let activeChunks else { throw StreamedWorldError.activeRegionRequired }
        for y in activeChunks.y {
            for x in activeChunks.x where !residency.resident.contains(ChunkPosition(x: x, y: y)) {
                throw StreamedWorldError.activeRegionNotResident(ChunkPosition(x: x, y: y))
            }
        }
    }
}

// MARK: - Heat exchange pass

extension Simulation {
    /// One tick of the heat exchange pass: every tile of the tick's colour with a
    /// warm row exchanges heat between its cells, with the cells to its right and
    /// above, and with its surroundings. A tile's turn comes every fourth tick.
    ///
    /// Chunks that are missing or outside `activeChunks` insulate and are never
    /// created. `exchangesWithAmbient` false closes the world off, so its total
    /// energy stays the same.
    mutating func runThermalExchangePass(tick: UInt64, workerCount: Int, activeChunks: ChunkRegion? = nil,
                                         exchangesWithAmbient: Bool = true) {
        precondition(workerCount > 0, "the heat exchange pass needs a worker")
        makeChunkStorageUnique()
        if !isKnownUniquelyReferenced(&thermalExchangeTable) { thermalExchangeTable = ThermalExchangeTable() }
        let table = thermalExchangeTable!
        defer { table.clear() }
        collectThermalCandidates(colour: Int(tick % UInt64(ThermalExchangeRules.ticksPerTurn)),
                                 activeChunks: activeChunks, into: table)
        guard !table.candidates.isEmpty else { return }

        let rows = ThermalPropertyTable.rows
        thermalExchangeCounts.tilesScanned += table.scan(
            exchangesWithAmbient: exchangesWithAmbient, rows: rows,
            chunk: { position in activeChunks?.contains(position) ?? true ? chunk(at: position) : nil })
        guard !table.work.isEmpty else { return }
        for item in table.work {
            table.makeWritable(entry: item.entry, tick: tick)
            if let rightEntry = item.rightEntry { table.makeWritable(entry: rightEntry, tick: tick) }
            if let upperEntry = item.upperEntry { table.makeWritable(entry: upperEntry, tick: tick) }
        }
        table.run(turn: tick / UInt64(ThermalExchangeRules.ticksPerTurn), workerCount: workerCount,
                  exchangesWithAmbient: exchangesWithAmbient, rows: rows)

        let wasRunningMaterialPass = isRunningMaterialPass
        isRunningMaterialPass = true
        defer { isRunningMaterialPass = wasRunningMaterialPass }
        for index in table.work.indices {
            mergeThermalWork(at: index, table: table)
        }
    }

    /// Collects the tiles of `colour` that own a pair with a warm row: a warm
    /// tile itself, the one to its left and the one below it.
    private func collectThermalCandidates(colour: Int, activeChunks: ChunkRegion?, into table: ThermalExchangeTable) {
        func collect(_ chunk: SimulationChunk, at position: ChunkPosition) {
            guard !chunk.warmTileRows.isEmpty, activeChunks?.contains(position) ?? true else { return }
            let tilesPerSide = PhasedChunkTable.tilesPerChunkSide
            for row in 0..<tilesPerSide {
                for column in 0..<tilesPerSide where chunk.warmTileRows[column, row] != 0 {
                    let x = position.x * tilesPerSide + column
                    let y = position.y * tilesPerSide + row
                    if PhasedChunkTable.colour(tileX: x, tileY: y) == colour {
                        table.candidates.append(ThermalExchangeTable.Tile(x: x, y: y))
                    } else if PhasedChunkTable.colour(tileX: x - 1, tileY: y) == colour {
                        table.candidates.append(ThermalExchangeTable.Tile(x: x - 1, y: y))
                    } else if chunk.warmTileRows[column, row] & 1 != 0,
                              PhasedChunkTable.colour(tileX: x, tileY: y - 1) == colour {
                        table.candidates.append(ThermalExchangeTable.Tile(x: x, y: y - 1))
                    }
                }
            }
        }
        for slot in allocatedSlots {
            if let chunk = chunks[slot] { collect(chunk, at: position(ofSlot: slot)) }
        }
        for (position, chunk) in overflowChunks {
            collect(chunk, at: position)
        }
    }

    /// Applies one unit's result to its chunks: row bits, publication, and for
    /// each phase change the acting rows, the cleared motion and the wake. A
    /// change of temperature alone publishes but wakes nothing.
    private mutating func mergeThermalWork(at index: Int, table: ThermalExchangeTable) {
        let item = table.work[index]
        let result = table.results[index]
        thermalExchangeCounts.tilesVisited += 1
        thermalExchangeCounts.add(result.counts)
        phaseChangeCounts.add(result.phaseChanges)
        let rightTile = ThermalExchangeTable.Tile(x: item.tile.x + 1, y: item.tile.y)
        let upperTile = ThermalExchangeTable.Tile(x: item.tile.x, y: item.tile.y + 1)

        func apply(_ tile: ThermalExchangeTable.Tile, rows: UInt32, isChanged: Bool) {
            guard isChanged, let chunk = chunk(at: tile.chunk) else { return }
            chunk.warmTileRows[tile.column, tile.row] |= rows
            insertDirty(chunk, at: tile.chunk)
        }
        apply(item.tile, rows: result.ownRows, isChanged: result.changedOwn)
        apply(rightTile, rows: result.rightRows, isChanged: result.changedRight)
        apply(upperTile, rows: result.upperRows, isChanged: result.changedUpper)

        for change in table.materialChanges(ofWork: index) {
            let tile = switch change.side {
            case .own: item.tile
            case .right: rightTile
            case .upper: upperTile
            }
            guard let chunk = chunk(at: tile.chunk) else { continue }
            let x = tile.column * PhasedChunkTable.tileSize + Int(change.column)
            let y = tile.row * PhasedChunkTable.tileSize + Int(change.row)
            let cellIndex = y * Self.chunkWidth + x
            if chunk.velocityYQ8.storage[cellIndex] != 0 { chunk.velocityYQ8.write { $0[cellIndex] = 0 } }
            if chunk.travelRemainderQ8.storage[cellIndex] != 0 {
                chunk.travelRemainderQ8.write { $0[cellIndex] = 0 }
            }
            let bit = UInt64(1) << UInt64(x)
            if MaterialBehavior.acts(for: change.previous) {
                chunk.actingCellCount -= 1
                chunk.actingRows[y] &= ~bit
            }
            if MaterialBehavior.acts(for: change.material) {
                chunk.actingCellCount += 1
                chunk.actingRows[y] |= bit
            }
            if isAdvancing { chunk.lastTouchedTick = self.tick &+ 1 }
            wakeChunk(at: CellPosition(x: tile.chunk.x * Self.chunkWidth + x, y: tile.chunk.y * Self.chunkWidth + y))
        }
    }
}

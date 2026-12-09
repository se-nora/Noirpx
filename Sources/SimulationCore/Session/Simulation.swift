import Darwin
import Dispatch

private func ordered(_ left: ChunkPosition, _ right: ChunkPosition) -> Bool {
    left.y == right.y ? left.x < right.x : left.y < right.y
}

/// The single owner of authoritative simulation state.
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
        /// still draw SplitMix64 each tick, which would diverge the digest.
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

        /// An empty chunk.
        convenience init() {
            self.init(cells: COWArray([Material](repeating: .empty, count: SimulationGrid.cellCount)),
                      thermalStates: COWArray([ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)),
                      velocityYQ8: COWArray([Int32](repeating: 0, count: SimulationGrid.cellCount)),
                      travelRemainderQ8: COWArray([Int32](repeating: 0, count: SimulationGrid.cellCount)))
        }

        /// A chunk over existing buffers (shared until written); the caller
        /// sets the counts, acting rows and dirty rect.
        init(cells: COWArray<Material>, thermalStates: COWArray<ThermalCellState>,
             velocityYQ8: COWArray<Int32>, travelRemainderQ8: COWArray<Int32>) {
            self.cells = cells
            self.thermalStates = thermalStates
            self.velocityYQ8 = velocityYQ8
            self.travelRemainderQ8 = travelRemainderQ8
        }
    }

    private struct LocalXIndices: Sequence {
        private let range: Range<Int>?
        private let chunk: SimulationChunk?
        private let row: Int

        init(range: Range<Int>) {
            self.range = range
            self.chunk = nil
            self.row = 0
        }

        init(chunk: SimulationChunk, row: Int) {
            self.range = nil
            self.chunk = chunk
            self.row = row
        }

        func makeIterator() -> Iterator {
            Iterator(range: range, chunk: chunk, row: row)
        }

        struct Iterator: IteratorProtocol {
            private let range: Range<Int>?
            private let chunk: SimulationChunk?
            private let row: Int
            private var nextIndex: Int

            fileprivate init(range: Range<Int>?, chunk: SimulationChunk?, row: Int) {
                self.range = range
                self.chunk = chunk
                self.row = row
                self.nextIndex = range?.lowerBound ?? 0
            }

            mutating func next() -> Int? {
                if let range {
                    guard nextIndex < range.upperBound else { return nil }
                    defer { nextIndex += 1 }
                    return nextIndex
                }
                guard nextIndex < SimulationGrid.chunkSize, let chunk else { return nil }
                let mask = chunk.actingRows[row] & (UInt64.max << UInt64(nextIndex))
                guard mask != 0 else { return nil }
                let index = mask.trailingZeroBitCount
                nextIndex = index + 1
                return index
            }
        }
    }

    /// Axis-aligned rectangle of dirty cells within a chunk, in local coordinates.
    /// All ranges are inclusive and clamped to [0, chunkWidth - 1].
    struct ChunkRect {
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
    private var randomState: UInt64
    /// Flat array of chunks within worldRect. Index: slot = (chunk.y - y.lowerBound) * width + (chunk.x - x.lowerBound).
    /// nil = no chunk allocated. Chunk is deallocated (set to nil) when occupiedCount reaches 0.
    private var chunks: [SimulationChunk?] {
        _read { yield chunkTable.slots }
        _modify {
            detachSharedChunkTable()
            yield &chunkTable.slots
        }
    }
    /// Overflow dictionary for chunks outside worldRect. Cold path; preserves ±1,000,000 coordinate contract.
    private var overflowChunks: [ChunkPosition: SimulationChunk] {
        _read { yield chunkTable.overflow }
        _modify {
            detachSharedChunkTable()
            yield &chunkTable.overflow
        }
    }
    /// Storage behind `chunks` and `overflowChunks`. A reference, so the tick's
    /// cell readers can hold it and see chunks allocated mid-pass. Copies of a
    /// `Simulation` share it until one of them writes. That separates which
    /// slots are occupied, not cell contents: `SimulationChunk` is a class.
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
    private var commands: [UInt64: [SimulationCommand]] = [:]
    /// True only during `advance()`. When true, `set()` stamps `lastTouchedTick = tick &+ 1`
    /// so the end-of-tick sleep check can test `lastTouchedTick == tick`.
    private var isAdvancing: Bool = false
    /// Set of chunk positions that were dirtied this tick (material, thermal, or entity change).
    /// Populated by `markDirty(at:)` and `markDirtyEdgeNeighbor`. Cleared by `takeDirtyChunks()`
    /// or at the start of the next tick (`advance()` line 413).
    private var dirtyChunks: Set<ChunkPosition> = []
    /// Bumped whenever `dirtyChunks` is cleared, so `SimulationChunk.dirtyGeneration`
    /// can prove membership without hashing on every cell write.
    private var dirtyGeneration: UInt64 = 1

    /// Set of chunk positions deallocated this tick (occupiedCount reached 0).
    /// Populated by `deallocateChunk(at:)`. Cleared by `takeRemovedChunks()` or at the
    /// start of the next tick (`advance()` line 414).
    private var removedChunksThisTick: Set<ChunkPosition> = []
    /// Cache box for previous tick's published chunk snapshots (copy-on-write reuse).
    /// Clean chunks share these ChunkSnapshot values (arrays shared via Swift COW);
    /// dirty/new chunks get fresh copies. Class box preserves Simulation value semantics
    /// while allowing the non-mutating snapshot getter to update state.
    private final class SnapshotCache {
        var chunks: [ChunkSnapshot] = []
        /// Tick whose data is cached. `UInt64.max` sentinel forces a full copy
        /// on the first `snapshot` call (empty cache). When the current tick
        /// differs from the cached tick, `snapshot` was skipped after a
        /// completed `advance()`, so `dirtyChunks` was already drained and all
        /// live chunks must be re-published fresh (full-copy fallback) to
        /// avoid publishing a stale cached snapshot.
        var tick: UInt64 = UInt64.max
    }
    private let previousSnapshotCache = SnapshotCache()

    /// Reusable state of the phased material pass: the chunk table with its
    /// recycle pool, one worker per worker index, the unit cursor, and the
    /// diagnostics of the last phased tick. A class box so `Simulation` stays a
    /// value; `advance` replaces it when a copy of this simulation shares it.
    private final class PhasedScratch {
        let table = PhasedChunkTable()
        let workers: [PhasedWorker]
        let cursor = PhasedWorker.UnitCursor()
        var diagnostics = PhasedChunkTable.Diagnostics()

        init(workerCount: Int) {
            workers = (0..<workerCount).map { _ in PhasedWorker() }
        }
    }
    private var phasedScratch: PhasedScratch?
    /// Test-only: records the largest reach of every phased cell access in
    /// `phasedDiagnostics.maxObservedReach`.
    var auditsPhasedReach = false
    /// Counters of the last phased tick; empty before the first one.
    var phasedDiagnostics: PhasedChunkTable.Diagnostics {
        phasedScratch?.diagnostics ?? PhasedChunkTable.Diagnostics()
    }

    /// Pending explosions queued from material behaviors, processed FIFO after the material pass.
    var pendingExplosions: [ExplosionInput] = []
    /// Explosion damage event from the completed tick; read by CaveRun for health application (deferred to player-health goal).
    var lastExplosionDamage: ExplosionDamageEvent?
    /// Presentation-only blast flash cells from the completed tick; excluded from digest.
    var lastBlastFlash: BlastFlash = BlastFlash(cells: [], tick: 0)
    /// Projectile paths recorded during the projectile pass; (projectileId, cells).
    /// Reset each tick; session-only data for creature hit detection.
    var lastProjectilePaths: [(projectileId: UInt64, cells: [CellPosition], damageType: DamageType, damageBonus: Int)] = []
    /// Optional audio playback delegate. Nil by default; set by the host to receive
    /// presentation-only audio events during the tick. Must be non-blocking.
    public var audioPlayback: AudioPlayback? = nil

    /// Sets the audio playback delegate. Public for SimBenchmark and other hosts.
    public mutating func setAudioPlayback(_ playback: AudioPlayback?) {
        audioPlayback = playback
    }

    /// Scratch state for audio contact detection (not in snapshot/digest).
    /// Class box with copy-on-write semantics to prevent cross-copy contamination.
    private final class SimulationScratch {
        var contactCandidates: [ContactCandidate] = []
        var contactSequence: UInt64 = 0
        var fireCadence: [Bucket16: UInt64] = [:]
        var characterBucketX: Int32 = 0
        var characterBucketY: Int32 = 0
    }
    private var audioScratch: SimulationScratch?

    /// Ensures `audioScratch` is uniquely referenced (COW) before mutation.
    @inline(__always)
    private mutating func ensureUniqueAudioScratch() {
        if !isKnownUniquelyReferenced(&audioScratch) {
            audioScratch = SimulationScratch()
        }
    }

    /// Ensures `audioScratch` is allocated (non-nil).
    @inline(__always)
    private mutating func ensureAudioScratch() {
        if audioScratch == nil {
            audioScratch = SimulationScratch()
        }
    }

    /// 16×16 cell bucket for spatial aggregation of contact events.
    private struct Bucket16: Hashable, Comparable {
        let x: Int32
        let y: Int32
        static func < (lhs: Bucket16, rhs: Bucket16) -> Bool {
            if lhs.y != rhs.y { return lhs.y < rhs.y }
            return lhs.x < rhs.x
        }
    }

    /// Classification result for a complete MaterialAction at the commit point.
    private enum ContactClass: Equatable {
        case oneOff(pair: (Material, Material), intensity: UInt8, position: CellPosition)
        case fireSpawn
        case movement
        case decay
        case none

        static func == (lhs: ContactClass, rhs: ContactClass) -> Bool {
            switch (lhs, rhs) {
            case (.oneOff(let lPair, let lInt, let lPos), .oneOff(let rPair, let rInt, let rPos)):
                return lPair.0 == rPair.0 && lPair.1 == rPair.1 && lInt == rInt && lPos == rPos
            case (.fireSpawn, .fireSpawn), (.movement, .movement), (.decay, .decay), (.none, .none):
                return true
            default:
                return false
            }
        }
    }

    /// A candidate contact event, collected during the material pass and selected
    /// into the best-16 buffer for playback after the pass.
    private struct ContactCandidate: Equatable {
        let primary: Material
        let secondary: Material       // same as primary for fire self-contact
        let position: CellPosition    // any cell inside the bucket where reaction occurred
        let intensity: UInt8          // 1..255, reaction-class dependent
        let isOneOff: Bool            // true = one-off reaction; false = sustained fire
        let bucket: Bucket16          // (bucketX, bucketY) — 16×16 cell bucket
        let sequence: UInt64          // per-tick detection sequence for stable tie-breaking
    }

    /// Priority key for candidate selection (lower = higher priority).
    private struct CandidatePriority: Comparable {
        let isSustainedFire: Bool
        let characterDistance: Int
        let bucketY: Int32
        let bucketX: Int32
        let primaryRaw: UInt8
        let secondaryRaw: UInt8
        let sequence: UInt64

        static func < (lhs: CandidatePriority, rhs: CandidatePriority) -> Bool {
            if lhs.isSustainedFire != rhs.isSustainedFire { return !lhs.isSustainedFire }
            if lhs.characterDistance != rhs.characterDistance { return lhs.characterDistance < rhs.characterDistance }
            if lhs.bucketY != rhs.bucketY { return lhs.bucketY < rhs.bucketY }
            if lhs.bucketX != rhs.bucketX { return lhs.bucketX < rhs.bucketX }
            if lhs.primaryRaw != rhs.primaryRaw { return lhs.primaryRaw < rhs.primaryRaw }
            if lhs.secondaryRaw != rhs.secondaryRaw { return lhs.secondaryRaw < rhs.secondaryRaw }
            return lhs.sequence < rhs.sequence
        }
    }

    /// Owner body cells for friendly fire gating. Set by the host (e.g., CaveRun) each tick.
    /// Contains the character's occupied cells. Empty by default (no friendly fire checks).
    public var ownerBodyCells: Set<CellPosition> = []
    /// Character position for audio prioritization (Chebyshev distance). Nil = distant.
    /// Not saved/digested; side input set by host each tick (e.g., CaveRun).
    public var characterPosition: CellPosition? = nil
    /// Active projectiles in the simulation. Advanced after material/explosion pass each tick.
    private var projectiles: [ProjectileEntity] = []
    /// Monotonically increasing ID for new projectiles.
    private var nextProjectileId: UInt64 = 1
    /// Active debris particles in the simulation. Advanced after projectiles each tick.
    /// Not saved (transient session state, like pendingExplosions/lastBlastFlash).
    private var debris: [DebrisParticle] = []
    /// Monotonically increasing ID for new debris particles.
    private var nextDebrisId: UInt64 = 1
    /// Active rigid bodies in the simulation. Advanced after debris each tick.
    /// Not saved (transient session state, like debris).
    var rigidBodies: [RigidBodyEntity] = []
    /// Monotonically increasing ID for new rigid bodies.
    private var nextRigidBodyId: UInt64 = 1
    /// Entity commands queued by tick (spawn, remove, applyImpulse).
    /// Applied in command phase after material commands, before material pass.
    var entityCommands: [UInt64: [RigidBodyCommand]] = [:]

    /// Computes the 16×16 bucket coordinate for a cell position.
    static func floorDiv16(_ x: Int) -> Int32 {
        x >= 0 ? Int32(x / 16) : Int32((x - 15) / 16)
    }

    /// Classifies a complete MaterialAction into a ContactClass at the commit point.
    /// Reads pre-write materials for all write positions before any writes are applied.
    private func classifyAction(
        actor: Material,
        sourcePos: CellPosition,
        actorThermal: ThermalCellState,
        writes: [(CellPosition, Material)],
        preWriteMaterials: [CellPosition: Material],
        thermalWrites: [(CellPosition, ThermalCellState)],
        moved: Set<CellPosition>
    ) -> ContactClass? {
        // No writes = no reaction
        guard !writes.isEmpty else { return ContactClass.none }
        
        // Track the first reaction position for one-off reactions
        var reactionPosition: CellPosition = sourcePos

        // Helper: check if a write is a movement (relocates actor without reaction)
        func isMovementWrite(_ writePos: CellPosition, _ writeMat: Material, _ preMat: Material) -> Bool {
            // Movement: actor moves into empty, or source/dest materials exchanged
            if preMat == .empty && writeMat == actor {
                // Actor moved into empty — check if source is also being emptied
                // (source emptying is implied by action.moved or separate write)
                return true
            }
            if preMat == actor && writeMat == .empty {
                // Source cell emptied — could be movement or decay
                // If there's a corresponding write of actor into empty nearby, it's movement
                return true
            }
            return false
        }

        // Check for movement (fall/swap/displace) — no reaction
        var allMovement = true
        for (writePos, writeMat) in writes {
            let preMat = preWriteMaterials[writePos] ?? .empty
            if !isMovementWrite(writePos, writeMat, preMat) {
                allMovement = false
                break
            }
        }
        if allMovement {
            return .movement
        }

        // Lava reactions
        if actor == .lava {
            var hasWaterToSteam = false
            var allLavaToSolid = true
            var hasEmptyToFire = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if preMat == .water && writeMat == .steam { hasWaterToSteam = true }
                if preMat == .lava && writeMat != .solid && writeMat != .empty { allLavaToSolid = false }
                if preMat == .empty && writeMat == .fire { hasEmptyToFire = true }
            }
            if hasWaterToSteam {
                // Lava + Water → Steam (one-off, high intensity)
                // Find the position where water turned to steam
                for (writePos, writeMat) in writes {
                    let preMat = preWriteMaterials[writePos] ?? .empty
                    if preMat == .water && writeMat == .steam {
                        reactionPosition = writePos
                        break
                    }
                }
                return .oneOff(pair: (.lava, .water), intensity: 200, position: reactionPosition)
            }
            if allLavaToSolid && !hasEmptyToFire {
                // Lava cools to solid — no audio event
                return .decay
            }
            // Other lava behavior — treat as fire spawn
            return .fireSpawn
        }

        // Acid reactions
        if actor == .acid {
            var hasSolidToEmpty = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if (preMat == .solid || preMat == .sand) && writeMat == .empty {
                    hasSolidToEmpty = true
                    reactionPosition = writePos
                }
            }
            if hasSolidToEmpty {
                // Acid dissolves solid/sand — one-off event
                return .oneOff(pair: (.acid, .solid), intensity: 180, position: reactionPosition)
            }
        }

        // Fire quench by water
        if actor == .fire {
            var hasWaterToSteam = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if preMat == .water && writeMat == .steam { hasWaterToSteam = true }
            }
            if hasWaterToSteam {
                return .oneOff(pair: (.fire, .water), intensity: 150, position: reactionPosition)
            }
            // Sustained fire: fire continues burning (thermal write for source maintains isBurning)
            for (writePos, thermal) in thermalWrites {
                if writePos == sourcePos && thermal.isBurning {
                    reactionPosition = sourcePos
                    return .fireSpawn  // Reuse fireSpawn for sustained fire
                }
            }
        }

        // Blood + Slime
        if actor == .blood || actor == .slime {
            var hasBloodSlime = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if (actor == .blood && preMat == .slime) || (actor == .slime && preMat == .blood) {
                    hasBloodSlime = true
                    reactionPosition = writePos
                }
            }
            if hasBloodSlime {
                return .oneOff(pair: (.blood, .slime), intensity: 160, position: reactionPosition)
            }
        }

        // Magic liquid transforms
        if actor == .magicLiquid {
            var hasTransform = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if preMat != .empty && preMat != .magicLiquid && writeMat != preMat && writeMat != .magicLiquid {
                    hasTransform = true
                }
            }
            if hasTransform {
                // Find the primary material being transformed
                for (writePos, writeMat) in writes {
                    let preMat = preWriteMaterials[writePos] ?? .empty
                    if preMat != .empty && preMat != .magicLiquid && writeMat != preMat && writeMat != .magicLiquid {
                        reactionPosition = writePos
                        return .oneOff(pair: (.magicLiquid, preMat), intensity: 140, position: reactionPosition)
                    }
                }
            }
        }

        // Steam condensation
        var allSteamToWater = true
        for (writePos, writeMat) in writes {
            let preMat = preWriteMaterials[writePos] ?? .empty
            if preMat == .steam {
                if writeMat != .water { allSteamToWater = false }
            }
        }
        if allSteamToWater {
            return .decay
        }

        return ContactClass.none
    }

    /// Inserts a one-off contact candidate into the best-16 buffer with dedup by (pair, bucket).
    /// Maintains priority order: one-off > sustained fire; character distance; bucket (y,x); pair; sequence.
    @inline(__always)
    private mutating func insertContactCandidate(_ candidate: ContactCandidate) {
        guard audioPlayback != nil else { return }
        ensureUniqueAudioScratch()
        // Dedup: if same key exists, keep the earlier (lower sequence) one
        if let existingIdx = audioScratch!.contactCandidates.firstIndex(where: {
            $0.primary == candidate.primary && $0.secondary == candidate.secondary && $0.bucket == candidate.bucket
        }) {
            if audioScratch!.contactCandidates[existingIdx].sequence <= candidate.sequence {
                return // Existing has higher or equal priority (earlier sequence)
            }
            audioScratch!.contactCandidates.remove(at: existingIdx)
        }
        // Insert maintaining priority order (will be fully sorted at drain)
        let priority = candidatePriority(candidate, characterPosition: self.characterPosition ?? CellPosition(x: 0, y: 0))
        var insertIdx = audioScratch!.contactCandidates.count
        for (idx, existing) in audioScratch!.contactCandidates.enumerated() {
            let existingPriority = candidatePriority(existing, characterPosition: self.characterPosition ?? CellPosition(x: 0, y: 0))
            if priority < existingPriority {
                insertIdx = idx
                break
            }
        }
        if insertIdx < audioScratch!.contactCandidates.count {
            audioScratch!.contactCandidates.insert(candidate, at: insertIdx)
        } else {
            audioScratch!.contactCandidates.append(candidate)
        }
        if audioScratch!.contactCandidates.count > 16 { audioScratch!.contactCandidates.removeLast() }
    }

    /// Inserts a sustained fire candidate (no cadence gate here — applied at global drain).
    /// Cadence key is bucket only (not pair+bucket), ensuring at most one fire event per bucket per window.
    @inline(__always)
    private mutating func insertContactCandidateFire(_ candidate: ContactCandidate, bucket: Bucket16) {
        guard audioPlayback != nil else { return }
        ensureUniqueAudioScratch()
        // Dedup by (primary, secondary, bucket) — distinct pairs in same bucket tracked separately
        if let existingIdx = audioScratch!.contactCandidates.firstIndex(where: {
            $0.primary == candidate.primary && $0.secondary == candidate.secondary && $0.bucket == candidate.bucket
        }) {
            if audioScratch!.contactCandidates[existingIdx].sequence <= candidate.sequence { return }
            audioScratch!.contactCandidates.remove(at: existingIdx)
        }
        // Insert maintaining priority order
        let priority = candidatePriority(candidate, characterPosition: self.characterPosition ?? CellPosition(x: 0, y: 0))
        var insertIdx = audioScratch!.contactCandidates.count
        for (idx, existing) in audioScratch!.contactCandidates.enumerated() {
            let existingPriority = candidatePriority(existing, characterPosition: self.characterPosition ?? CellPosition(x: 0, y: 0))
            if priority < existingPriority {
                insertIdx = idx
                break
            }
        }
        if insertIdx < audioScratch!.contactCandidates.count {
            audioScratch!.contactCandidates.insert(candidate, at: insertIdx)
        } else {
            audioScratch!.contactCandidates.append(candidate)
        }
        if audioScratch!.contactCandidates.count > 16 { audioScratch!.contactCandidates.removeLast() }
    }

    /// Computes priority key for a contact candidate.
    private func candidatePriority(_ candidate: ContactCandidate, characterPosition: CellPosition) -> CandidatePriority {
        let charBucket = Bucket16(
            x: Self.floorDiv16(characterPosition.x),
            y: Self.floorDiv16(characterPosition.y)
        )
        let charDist = max(abs(candidate.bucket.x - charBucket.x), abs(candidate.bucket.y - charBucket.y))
        return CandidatePriority(
            isSustainedFire: !candidate.isOneOff,
            characterDistance: Int(charDist),
            bucketY: candidate.bucket.y,
            bucketX: candidate.bucket.x,
            primaryRaw: candidate.primary.rawValue,
            secondaryRaw: candidate.secondary.rawValue,
            sequence: candidate.sequence
        )
    }

    /// Internal test hook to inject a material contact audio event directly into the
    /// detection pipeline without running a full material tick.
    /// - Parameters:
    ///   - primary: The primary material involved in the contact.
    ///   - secondary: The secondary material (may equal primary for self-contact).
    ///   - position: The cell position where the contact occurred.
    ///   - intensity: The intensity of the contact (0-255).
    mutating func _injectMaterialContactAudio(
        primary: Material,
        secondary: Material,
        position: CellPosition,
        intensity: UInt8
    ) {
        guard audioPlayback != nil else { return }
        ensureAudioScratch()
        ensureUniqueAudioScratch()
        let bucket = Bucket16(
            x: Self.floorDiv16(position.x),
            y: Self.floorDiv16(position.y)
        )
        let candidate = ContactCandidate(
            primary: primary,
            secondary: secondary,
            position: position,
            intensity: intensity,
            isOneOff: true,
            bucket: bucket,
            sequence: audioScratch!.contactSequence
        )
        audioScratch!.contactSequence &+= 1
        insertContactCandidate(candidate)
    }

    /// Creates a new simulation with the given seed and world rectangle.
    /// - Parameters:
    ///   - seed: The world seed for deterministic generation and RNG.
    ///   - worldRect: The bounded chunk region stored in a flat array. Default is
    ///     a 16×16 region (256 slots) centered at origin, covering all verified
    ///     world sizes (max 1024×512, origin at (-w/2, -h/2) → chunks x:-8..7, y:-4..3).
    ///     Chunks outside this rect use a cold-path overflow dictionary preserving the
    ///     ±1,000,000 coordinate contract.
    ///   - schedule: How `advance` runs the material pass. Default `.scan`.
    public init(seed: UInt64, worldRect: ChunkRegion = ChunkRegion(x: -8...7, y: -8...7),
                schedule: SimulationSchedule = .scan) {
        self.seed = seed
        self.randomState = seed
        self.worldRect = worldRect
        self.schedule = schedule
        self.chunkTable = ChunkTable(slots: [SimulationChunk?](repeating: nil, count: worldRect.chunkCount))
    }

    /// Gives this value its own chunk table before a write. `advance()` calls it
    /// once up front and then writes in place, because its readers hold the table.
    private mutating func detachSharedChunkTable() {
        guard !isAdvancing, !isKnownUniquelyReferenced(&chunkTable) else { return }
        chunkTable = ChunkTable(slots: chunkTable.slots, overflow: chunkTable.overflow)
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

    /// Returns the mutable chunk at `position`, creating it lazily when `create`
    /// is true. Never allocates when `create` is false.
    private mutating func chunkMutating(at position: ChunkPosition, create: Bool) -> SimulationChunk? {
        if let slot = slot(for: position) {
            if let existing = chunks[slot] { return existing }
            guard create, admitsAllocation(at: position) else { return nil }
            let newChunk = SimulationChunk()
            chunks[slot] = newChunk
            allocatedSlots.insert(slot)
            return newChunk
        } else {
            if let existing = overflowChunks[position] { return existing }
            guard create, admitsAllocation(at: position) else { return nil }
            let newChunk = SimulationChunk()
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
         commands: [UInt64: [SimulationCommand]], schedule: SimulationSchedule = .scan) {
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
                  schedule: schedule)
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
    init(seed: UInt64, tick: UInt64, randomState: UInt64, worldRect: ChunkRegion,
         chunksWithMotion: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState],
                                            velocityYQ8: [Int32], travelRemainderQ8: [Int32])],
         commands: [UInt64: [SimulationCommand]], schedule: SimulationSchedule = .scan) {
        self.seed = seed
        self.tick = tick
        self.randomState = randomState
        self.worldRect = worldRect
        self.schedule = schedule
        self.chunkTable = ChunkTable(slots: [SimulationChunk?](repeating: nil, count: worldRect.chunkCount))
        self.commands = commands

        for (position, (cells, thermalStates, velocityYQ8, travelRemainderQ8)) in chunksWithMotion {
            // Decoder guarantees cells/thermalStates are exactly SimulationGrid.cellCount
            // by validating cellCount <= 4096 per chunk and materializing fixed-size arrays.
            let chunk = SimulationChunk()
            var occupied = 0
            var acting = 0
            for (index, material) in cells.enumerated() where material != .empty {
                chunk.cells.write { $0[index] = material }
                chunk.thermalStates.write { $0[index] = thermalStates[index] }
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

    public var snapshot: SimulationSnapshot {
        // Read dirty set without clearing (drained at next advance() start or by future incremental publisher)
        let dirtySet = dirtyChunks

        // If the cached tick differs from the current tick, `snapshot` was skipped after
        // a completed `advance()`. The `dirtyChunks` set was already cleared at the start
        // of the new tick, so we cannot rely on it. Force a full copy of all live chunks
        // to guarantee the published snapshot reflects the current tick.
        let fullCopy = previousSnapshotCache.tick != tick

        // Fast lookup of cached ChunkSnapshot by position
        var previousByPosition: [ChunkPosition: ChunkSnapshot] = [:]
        previousByPosition.reserveCapacity(previousSnapshotCache.chunks.count)
        for chunk in previousSnapshotCache.chunks {
            previousByPosition[chunk.position] = chunk
        }

        // Collect current live chunk positions (in-rect + overflow)
        var currentPositions: [ChunkPosition] = []
        currentPositions.reserveCapacity(allocatedSlots.count + overflowChunks.count)
        for slot in allocatedSlots {
            let x = worldRect.x.lowerBound + slot % worldRect.width
            let y = worldRect.y.lowerBound + slot / worldRect.width
            currentPositions.append(ChunkPosition(x: x, y: y))
        }
        for (pos, _) in overflowChunks {
            currentPositions.append(pos)
        }

        // Sort by ChunkPosition for deterministic digest
        currentPositions.sort { ordered($0, $1) }

        // Build `all` dict with COW reuse:
        // - fullCopy OR dirty OR missing from cache → fresh from live SimulationChunk
        // - clean → cached ChunkSnapshot (COW buffer share)
        var all: [ChunkPosition: ChunkSnapshot] = [:]
        all.reserveCapacity(currentPositions.count)
        for pos in currentPositions {
            if fullCopy || dirtySet.contains(pos) || previousByPosition[pos] == nil {
                guard let liveChunk = chunk(at: pos) else { continue }
                all[pos] = ChunkSnapshot(
                    position: pos,
                    cells: liveChunk.cells,
                    thermalStates: liveChunk.thermalStates,
                    velocityYQ8: liveChunk.velocityYQ8,
                    travelRemainderQ8: liveChunk.travelRemainderQ8
                )
            } else {
                all[pos] = previousByPosition[pos]!
            }
        }

        // Build dirty array from dirtySet positions, in canonical order, using `all` values
        var dirty: [ChunkSnapshot] = []
        dirty.reserveCapacity(dirtySet.count)
        for pos in currentPositions where dirtySet.contains(pos) {
            if let snap = all[pos] { dirty.append(snap) }
        }

        let fullKeys = Set(all.keys)
        let allCount = all.count

        // Update cache for next tick
        previousSnapshotCache.chunks = currentPositions.compactMap { all[$0] }
        previousSnapshotCache.tick = tick

        // Return SimulationSnapshot with IncrementalChunks
        return SimulationSnapshot(
            tick: tick,
            seed: seed,
            randomState: randomState,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: dirty,
                fullKeys: fullKeys,
                allCount: allCount,
                all: all
            ),
            blastFlash: lastBlastFlash,
            projectiles: projectiles.map { $0.snapshot() },
            debris: debris.map { $0.snapshot() },
            rigidBodies: rigidBodies.map { RigidBodySnapshot(from: $0) }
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
    /// Call this **after** `snapshot` in the same tick so `previousSnapshotCache` is current.
    /// The full snapshot and incremental snapshots share underlying cell/thermal storage via
    /// Swift's built-in array copy-on-write; no manual reuse logic is required.
    ///
    /// `removed` excludes chunks that were deallocated and re-created in the same tick — those
    /// land only in `dirty`. `dirty` is sorted by (chunkY, chunkX) for deterministic replay.
    /// `allKeys` is the full validity set of all active chunk positions (in-rect + overflow).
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
        var allKeys: Set<ChunkPosition> = []
        allKeys.reserveCapacity(allocatedSlots.count + overflowChunks.count)
        for slot in allocatedSlots {
            let x = worldRect.x.lowerBound + slot % worldRect.width
            let y = worldRect.y.lowerBound + slot / worldRect.width
            allKeys.insert(ChunkPosition(x: x, y: y))
        }
        for pos in overflowChunks.keys {
            allKeys.insert(pos)
        }

        return IncrementalSnapshot(dirty: dirtySnapshots, removed: removed, allKeys: allKeys)
    }

    // MARK: - Save / load (Cave Run v2)

    /// Encodes this simulation's current state to the Cave Run v2 save format.
    /// - Parameters:
    ///   - digest: The header digest (typically `snapshot.digest`) to embed so
    ///     decoders can verify material-state integrity.
    ///   - character: The persisted character state (position, grounded,
    ///     verticalVelocity, verticalRemainder).
    /// - Returns: Full file bytes (24-byte NRSV header + v2 payload).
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
            characterPosition: characterPosition,
            characterGrounded: characterGrounded,
            characterVerticalVelocity: characterVerticalVelocity,
            characterVerticalRemainder: characterVerticalRemainder
        )
    }

    /// Replaces this simulation's state with the contents of a v2 Cave Run save
    /// blob, preserving enqueue order of queued commands.
    /// - Parameters:
    ///   - bytes: Full file bytes (24-byte NRSV header + v2 payload).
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
        let restored = Simulation(
            seed: decoded.seed,
            tick: decoded.tick,
            randomState: decoded.randomState,
            worldRect: worldRect,
            chunks: decoded.chunks,
            commands: decoded.commands,
            schedule: schedule
        )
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

        let restored = Simulation(
            seed: state.seed,
            tick: state.tick,
            randomState: state.randomState,
            worldRect: worldRect,
            chunksWithMotion: restoredChunks,
            commands: state.commands,
            schedule: schedule
        )
        self = restored
    }

    public mutating func enqueue(_ command: SimulationCommand) throws {
        guard command.tick > tick else {
            throw SimulationError.commandTickNotInFuture
        }
        try SimulationGrid.validate(command.position)
        commands[command.tick, default: []].append(command)
    }

    /// Game rules may remove sand after physics, before publishing the completed game tick.
    mutating func excavateSand(at position: CellPosition) {
        guard isInBounds(position), material(at: position) == .sand else { return }
        set(.empty, at: position)
    }

    public func materialForGameplay(at position: CellPosition) -> Material {
        material(at: position)
    }

    /// Advances one tick, restricting physics to the optional chunk region.
    public mutating func advance(activeChunks: ChunkRegion? = nil, characterPosition: CellPosition? = nil) throws {
        self.characterPosition = characterPosition
        try validateResidentActiveRegion(activeChunks)
        let (nextTick, overflow) = tick.addingReportingOverflow(1)
        guard !overflow else {
            throw SimulationError.tickOverflow
        }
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

        // Enable stamping during this advance. Stamps use nextTick (the in-progress tick)
        // so the end-of-tick sleep check can compare against tick (which will be nextTick).
        detachSharedChunkTable()
        isAdvancing = true
        dirtyChunks.removeAll(keepingCapacity: true)
        dirtyGeneration &+= 1
        removedChunksThisTick.removeAll()
        for command in tickCommands {
            // Repainting a material onto itself is a held brush or pour, not a
            // replacement: keep its motion or the stream would hang in place.
            let heldMotion = command.material != .empty
                && material(at: command.position) == command.material
                ? motionUnchecked(at: command.position) : .zero
            set(command.material, at: command.position)
            if heldMotion != .zero {
                setMotionState(heldMotion, at: command.position)
            }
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

        // Shared MovedTracker backed by per-chunk stamp arrays.
        // Readers hold the live chunk table so mid-pass allocations are visible.
        let table = chunkTable
        let currentTick = nextTick
        let worldRectContains = worldRect.contains
        // Single source of truth for per-cell stamp access via live chunk storage.
        // Both paths (CellPosition and fast chunk-local) share this logic so they
        // never diverge. Reads see mutations from earlier cells because the closures
        // read the live chunk table.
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
            },
            containsFast: stampContains,
            insertFast: stampInsert
        )

        // Reset explosion damage for this tick.
        lastExplosionDamage = nil
        // Reset projectile paths for this tick.
        lastProjectilePaths.removeAll(keepingCapacity: true)

        // The material pass. The scan visits active cells in one global
        // y-then-x order on this thread; the phased schedule runs four
        // checkerboard phases of tiles on its workers.
        isRunningMaterialPass = true
        if let workerCount = schedule.phasedWorkerCount {
            advancePhasedMaterialPass(workerCount: workerCount, activeChunks: activeChunks, nextTick: nextTick, characterPosition: characterPosition)
        } else {
            // Build position stream in chunk-row-band-major order:
            // Collect active chunks, sort by (chunkY, chunkX), then iterate local y-then-x.
            // This yields exact global y-then-x order without per-cell sorting.
            typealias ActiveChunk = (pos: ChunkPosition, contents: SimulationChunk, isActing: Bool, dirtyRect: ChunkRect?)
            var activeChunksList: [ActiveChunk] = []

            // In-rect chunks from the allocated-slot index
            for slot in allocatedSlots {
                guard let contents = chunks[slot] else { continue }
                let chunkX = worldRect.x.lowerBound + slot % worldRect.width
                let chunkY = worldRect.y.lowerBound + slot / worldRect.width
                let chunkPos = ChunkPosition(x: chunkX, y: chunkY)
                guard activeChunks?.contains(chunkPos) ?? true else { continue }
                activeChunksList.append((chunkPos, contents, contents.actingCellCount > 0, contents.dirtyRect))
            }

            // Overflow chunks from dictionary
            for (chunkPos, contents) in overflowChunks {
                guard activeChunks?.contains(chunkPos) ?? true else { continue }
                activeChunksList.append((chunkPos, contents, contents.actingCellCount > 0, contents.dirtyRect))
            }

            // Sort chunks by (chunkY, chunkX) for global y-then-x order.
            activeChunksList.sort { ($0.pos.y, $0.pos.x) < ($1.pos.y, $1.pos.x) }

            // Cells are processed in chunk-row-band-major order:
            // chunkY (outer) → localY → chunkX (chunks within row) → localX.
            // This reproduces the exact global y-then-x order of the old collect+sort
            // without building a sorted [CellPosition] array.

            // Pre-allocate movedStamp for every chunk that will appear in this tick's
            // position stream. SimulationChunk is a class, so mutating through a
            // reference is visible via the same object held by chunks/overflowChunks.
            for entry in activeChunksList {
                if entry.contents.movedStamp == nil {
                    entry.contents.movedStamp = [UInt64](repeating: 0, count: SimulationGrid.cellCount)
                }
            }

            // Per-tick closures (created once, reused for all cells). These capture
            // only tick-invariant values (self, activeChunks), so no per-cell allocation.
            let canVisit: (CellPosition) -> Bool = { pos in
                Self.coordinateBounds.contains(pos.x) && Self.coordinateBounds.contains(pos.y)
                    && (activeChunks?.contains(SimulationGrid.locate(pos).0) ?? true)
            }

            // Per-tick material/thermal readers backed by the live chunk table.
            // Hoisted out of the cell loop: capturing the table (not `self`) avoids
            // copying the whole Simulation struct twice per acting cell. Reads see
            // mutations from earlier cells because the table is the live storage.
            let materialAt: (CellPosition) -> Material = { [table, worldRect] pos in
                let (chunkPos, index) = SimulationGrid.locate(pos)
                if worldRect.contains(chunkPos) {
                    let slot = (chunkPos.y - worldRect.y.lowerBound) * worldRect.x.count
                        + (chunkPos.x - worldRect.x.lowerBound)
                    return table.slots[slot]?.cells.storage[index] ?? .empty
                }
                return table.overflow[chunkPos]?.cells.storage[index] ?? .empty
            }
            let thermalAt: (CellPosition) -> ThermalCellState = { [table, worldRect] pos in
                let (chunkPos, index) = SimulationGrid.locate(pos)
                if worldRect.contains(chunkPos) {
                    let slot = (chunkPos.y - worldRect.y.lowerBound) * worldRect.x.count
                        + (chunkPos.x - worldRect.x.lowerBound)
                    return table.slots[slot]?.thermalStates.storage[index] ?? .zero
                }
                return table.overflow[chunkPos]?.thermalStates.storage[index] ?? .zero
            }
            let motionAt: (CellPosition) -> MaterialMotionState = { [table, worldRect] pos in
                let (chunkPos, index) = SimulationGrid.locate(pos)
                let velocity: Int32
                let remainder: Int32
                if worldRect.contains(chunkPos) {
                    let slot = (chunkPos.y - worldRect.y.lowerBound) * worldRect.x.count
                        + (chunkPos.x - worldRect.x.lowerBound)
                    guard let chunk = table.slots[slot] else { return .zero }
                    velocity = chunk.velocityYQ8.storage[index]
                    remainder = chunk.travelRemainderQ8.storage[index]
                } else {
                    guard let chunk = table.overflow[chunkPos] else { return .zero }
                    velocity = chunk.velocityYQ8.storage[index]
                    remainder = chunk.travelRemainderQ8.storage[index]
                }
                return MaterialMotionState(velocityYQ8: velocity, travelRemainderQ8: remainder)
            }

            // Process cells in chunk-row-band-major order: chunkY → localY → chunkX → localX.
    // Groups chunks by chunkY for band-major iteration, reproducing exact
    // global y-then-x order without a collect+sort pass.
            var chunksByY: [Int: [ActiveChunk]] = [:]
            for entry in activeChunksList {
                chunksByY[entry.pos.y, default: []].append(entry)
            }
            let sortedChunkYs = chunksByY.keys.sorted()

            for chunkY in sortedChunkYs {
                let chunksAtRow = chunksByY[chunkY]! // already sorted by chunkX
                for localY in 0..<Self.chunkWidth {
                    let rowBase = localY * Self.chunkWidth
                    for entry in chunksAtRow {
                        let chunkX = entry.pos.x
                        let contents = entry.contents
                        let isActing = entry.isActing
                        let dirtyRect = entry.dirtyRect
                        let chunkPos = ChunkPosition(x: chunkX, y: chunkY)

                        // Determine if this localY is in the scan range for this chunk.
                        let xIndices: LocalXIndices
                        if isActing {
                            xIndices = LocalXIndices(chunk: contents, row: localY)
                        } else if let rect = dirtyRect, rect.minY <= localY && localY <= rect.maxY {
                            xIndices = LocalXIndices(range: rect.minX..<(rect.maxX + 1))
                        } else {
                            continue // asleep or dirty rect doesn't cover this row
                        }

                        for localX in xIndices {
                            let index = rowBase + localX
                            guard contents.cells.storage[index] != .empty else { continue }
                            guard !moved.containsFast(chunkPos: chunkPos, localIndex: index) else { continue }
                            let position = CellPosition(
                                x: chunkX * Self.chunkWidth + localX,
                                y: chunkY * Self.chunkWidth + localY
                            )
                            let cellMaterial = contents.cells.storage[index]

                            guard MaterialBehavior.acts(for: cellMaterial) else { continue }
                            let usesDir = MaterialBehavior.usesDirection(for: cellMaterial)
                            let direction = usesDir ? (nextRandom() & 1 == 0 ? -1 : 1) : 0

                            // RNG closure for random diagonal/horizontal ordering in liquids.
                            // Consumes nextRandom() stream to maintain determinism.
                            let rng = usesDir ? { self.nextRandom() & 1 == 0 } : { false }
                            let verticalMaterialAt: (Int) -> Material? = {
                                [table, worldRect, activeChunks]
                                verticalOffset in
                                let targetY = position.y + verticalOffset
                                guard Self.coordinateBounds.contains(targetY) else { return nil }
                                var targetLocalY = localY + verticalOffset
                                var targetChunkY = chunkY
                                if targetLocalY < 0 {
                                    targetLocalY += Self.chunkWidth
                                    targetChunkY -= 1
                                } else if targetLocalY >= Self.chunkWidth {
                                    targetLocalY -= Self.chunkWidth
                                    targetChunkY += 1
                                }
                                let targetChunk = ChunkPosition(x: chunkX, y: targetChunkY)
                                guard activeChunks?.contains(targetChunk) ?? true else { return nil }
                                let targetIndex = targetLocalY * Self.chunkWidth + localX
                                if targetChunkY == chunkY {
                                    return contents.cells.storage[targetIndex]
                                }
                                if worldRect.contains(targetChunk) {
                                    let slot = (targetChunk.y - worldRect.y.lowerBound) * worldRect.x.count
                                        + (targetChunk.x - worldRect.x.lowerBound)
                                    return table.slots[slot]?.cells.storage[targetIndex] ?? .empty
                                }
                                return table.overflow[targetChunk]?.cells.storage[targetIndex] ?? .empty
                            }

                            let action: MaterialAction
                            if cellMaterial == .sand {
                                action = MaterialVelocityResolver.resolve(
                                    material: cellMaterial,
                                    source: position,
                                    velocity: motionAt(position),
                                    destinations: [],
                                    fallbackAction: { MaterialAction() },
                                    direction: direction,
                                    maximumY: Self.coordinateBounds.upperBound,
                                    canVisit: canVisit,
                                    materialAt: materialAt,
                                    verticalMaterialAt: verticalMaterialAt,
                                    moved: moved,
                                    thermal: thermalAt,
                                    rng: rng
                                )
                            } else {
                                let destinations = MaterialBehavior.destinations(
                                    for: cellMaterial,
                                    source: position,
                                    direction: direction,
                                    canVisit: canVisit,
                                    materialAt: materialAt,
                                    rng: rng
                                )
                                let secondary = MaterialBehavior.secondaryDestinations(
                                    for: cellMaterial,
                                    source: position,
                                    direction: direction,
                                    canVisit: canVisit,
                                    materialAt: materialAt,
                                    rng: rng
                                )
                                let fallbackAction = cellMaterial == .steam ? MaterialAction() : MaterialBehavior.resolve(
                                    for: cellMaterial,
                                    source: position,
                                    current: cellMaterial,
                                    destinations: destinations,
                                    direction: direction,
                                    maximumY: Self.coordinateBounds.upperBound,
                                    canVisit: canVisit,
                                    materialAt: materialAt,
                                    moved: moved,
                                    secondary: secondary,
                                    thermal: thermalAt,
                                    rng: rng
                                )
                                if cellMaterial == .water || cellMaterial == .steam {
                                    action = MaterialVelocityResolver.resolve(
                                        material: cellMaterial,
                                        source: position,
                                        velocity: motionAt(position),
                                        destinations: destinations,
                                        fallbackAction: { fallbackAction },
                                        direction: direction,
                                        maximumY: Self.coordinateBounds.upperBound,
                                        canVisit: canVisit,
                                        materialAt: materialAt,
                                        verticalMaterialAt: verticalMaterialAt,
                                        moved: moved,
                                        thermal: thermalAt,
                                        rng: rng
                                    )
                                } else {
                                    action = fallbackAction
                                }
                            }

                            if let verticalMove = action.verticalMove {
                                applyVerticalMove(verticalMove)
                                if verticalMove.direction > 0 {
                                    for step in 1...verticalMove.stepCount {
                                        moved.insert(CellPosition(
                                            x: verticalMove.source.x,
                                            y: verticalMove.source.y + step
                                        ))
                                    }
                                } else {
                                    // Rows below are already scanned, but the cell can still be
                                    // displaced this tick unless it is marked as moved.
                                    moved.insert(verticalMove.destination)
                                }
                                continue
                            }

                            if action.writes.isEmpty && action.moved.isEmpty
                                && action.thermalTransfers.isEmpty && action.thermalWrites.isEmpty
                                && action.motionWrites.isEmpty && action.explosions.isEmpty {
                                continue
                            }

                            // === AUDIO DETECTION: Classify action at commit point (before writes applied) ===
                            if audioPlayback != nil {
                                ensureAudioScratch()
                                // Snapshot pre-write materials for all write positions
                                var preWriteMaterials: [CellPosition: Material] = [:]
                                preWriteMaterials.reserveCapacity(action.writes.count)
                                for (writePos, _) in action.writes {
                                    preWriteMaterials[writePos] = materialAt(writePos)
                                }
                                // Classify the complete action
                                if let contactClass = classifyAction(
                                    actor: cellMaterial,
                                    sourcePos: position,
                                    actorThermal: thermalAt(position),
                                    writes: action.writes,
                                    preWriteMaterials: preWriteMaterials,
                                    thermalWrites: action.thermalWrites,
                                    moved: Set(action.moved)
                                ) {
                                    switch contactClass {
                                    case .oneOff(let pair, let intensity, let reactionPos):
                                        let bucket = Bucket16(
                                            x: Self.floorDiv16(reactionPos.x),
                                            y: Self.floorDiv16(reactionPos.y)
                                        )
                                        // Store ordered pair (min/max rawValue) for stable dedup
                                        let orderedPair: (Material, Material) = (pair.0.rawValue <= pair.1.rawValue) ? pair : (pair.1, pair.0)
                                        let candidate = ContactCandidate(
                                            primary: orderedPair.0,
                                            secondary: orderedPair.1,
                                            position: reactionPos,
                                            intensity: intensity,
                                            isOneOff: true,
                                            bucket: bucket,
                                            sequence: audioScratch!.contactSequence
                                        )
                                        audioScratch!.contactSequence &+= 1
                                        insertContactCandidate(candidate)
                                    case .fireSpawn:
                                        // Fire spawn from lava (silent) — do nothing
                                        break
                                    case .movement, .decay, .none:
                                        break
                                    }
                                }
                            }

                            // === SUSTAINED FIRE COLLECTION: at cell visit (fire or burning flammable) ===
                            if audioPlayback != nil {
                                ensureAudioScratch()
                                ensureUniqueAudioScratch()
                                let currentThermal = thermalAt(position)
                                if cellMaterial == .fire || currentThermal.isBurning {
                                    let bucket = Bucket16(
                                        x: Self.floorDiv16(position.x),
                                        y: Self.floorDiv16(position.y)
                                    )
                                    let intensity: UInt8
                                    if cellMaterial == .fire {
                                        let elapsed = currentThermal.fireElapsed
                                        intensity = UInt8(min(255, 50 + elapsed / 10))
                                    } else {
                                        intensity = UInt8(min(255, 80 + currentThermal.heat / 100))
                                    }
                                    let candidate = ContactCandidate(
                                        primary: cellMaterial,
                                        secondary: cellMaterial,
                                        position: position,
                                        intensity: intensity,
                                        isOneOff: false,
                                        bucket: bucket,
                                        sequence: audioScratch!.contactSequence
                                    )
                                    audioScratch!.contactSequence &+= 1
                                    insertContactCandidateFire(candidate, bucket: bucket)
                                }
                            }

                            let transfers = Dictionary(uniqueKeysWithValues: action.thermalTransfers.map {
                                ($0.destination, thermalUnchecked(at: $0.source))
                            })
                            let motionTransfers = action.thermalTransfers.map {
                                (destination: $0.destination, material: materialAt($0.source), motion: motionAt($0.source))
                            }
                            for (writePos, writeMat) in action.writes {
                                let state = transfers[writePos] ?? thermalUnchecked(at: writePos)
                                set(writeMat, at: writePos, thermal: state)
                            }
                            for (writePos, state) in action.thermalWrites {
                                set(material(at: writePos), at: writePos, thermal: state)
                            }
                            // Motion follows its material only; a reaction that transformed the
                            // destination must not inherit motion valid for the old material.
                            for transfer in motionTransfers
                            where material(at: transfer.destination) == transfer.material {
                                setMotionState(transfer.motion, at: transfer.destination)
                            }
                            for (writePos, state) in action.motionWrites {
                                setMotionState(state, at: writePos)
                            }
                            moved.formUnion(action.moved)
                            pendingExplosions.append(contentsOf: action.explosions)
                        }
                    }
                }
            }
        }
        isRunningMaterialPass = false

        // === AUDIO DRAIN: play collected contact events in priority order ===
        if let playback = audioPlayback, let scratch = audioScratch, !scratch.contactCandidates.isEmpty {
            let characterPosition = self.characterPosition ?? CellPosition(x: 0, y: 0)
            let nextTick = self.tick + 1
            // Sort by priority (lower = higher priority)
            var candidates = scratch.contactCandidates
            candidates.sort { a, b in
                candidatePriority(a, characterPosition: characterPosition) < candidatePriority(b, characterPosition: characterPosition)
            }
            // Play up to 16 events, applying fire cadence gate (single policy: at most once per 10 ticks/bucket)
            var emittedFireBuckets: Set<Bucket16> = []
            for candidate in candidates.prefix(16) {
                if !candidate.isOneOff {
                    // Fire cadence gate: at most once per 10 ticks per bucket
                    // A bucket with no earlier emit always plays
                    if let lastEmitTick = scratch.fireCadence[candidate.bucket],
                       nextTick - lastEmitTick < 10 { continue } // rate limited
                    emittedFireBuckets.insert(candidate.bucket)
                }
                playback.play(.materialContact(
                    material: candidate.primary,
                    secondaryMaterial: candidate.secondary == candidate.primary ? nil : candidate.secondary,
                    position: candidate.position,
                    intensity: candidate.intensity,
                    tick: nextTick
                ))
            }
            // Update fire cadence for emitted fire events
            for bucket in emittedFireBuckets {
                scratch.fireCadence[bucket] = nextTick
            }
            // Prune stale entries (buckets not burning for 30+ ticks)
            scratch.fireCadence = scratch.fireCadence.filter { nextTick - $0.value <= 30 }
            audioScratch?.contactCandidates.removeAll()
            audioScratch?.contactSequence = 0
        }

        // Process pending explosions FIFO after material pass, before tick publish.
        // Bounded by maxChainDepth: requests beyond the depth cap are dropped,
        // not carried over — the queue is not part of saved state and must not
        // leak across ticks (save/restore would silently lose them).
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        var allFlashCells: [CellPosition] = []
        let blastFlashCells = processPendingExplosions(tick: nextTick, explodedCells: &explodedCells, blastCellCount: &blastCellCount, activeChunks: activeChunks)
        allFlashCells.append(contentsOf: blastFlashCells)
        pendingExplosions.removeAll()

        // Union blast-affected cells into moved to prevent double-update in this tick.
        moved.formUnion(Array(explodedCells))

        // PROJECTILE PASS: advance projectiles after explosions, before tick publish.
        // Returns projectile-triggered flash cells for accumulation into allFlashCells.
        let projectileFlashCells = advanceProjectiles(tick: nextTick, moved: &moved, activeChunks: activeChunks)
        allFlashCells.append(contentsOf: projectileFlashCells)

        // DEBRIS PASS: advance debris particles after projectiles, before tick publish
        advanceDebris(tick: nextTick, moved: &moved, activeChunks: activeChunks)

        // RIGID BODY PASS: advance rigid bodies after debris, before tick publish
        let rigidBodyFlash = advanceRigidBodies(tick: nextTick, moved: &moved, activeChunks: activeChunks)
        allFlashCells.append(contentsOf: rigidBodyFlash)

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

        // Disable stamping; from here on, set() writes (e.g., excavateSand) must NOT stamp.
        isAdvancing = false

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
                    let chunkX = worldRect.x.lowerBound + slot % worldRect.width
                    let chunkY = worldRect.y.lowerBound + slot / worldRect.width
                    let chunkPos = ChunkPosition(x: chunkX, y: chunkY)
                    dirtyChunks.remove(chunkPos)
                    contents.dirtyGeneration = 0
                } else if contents.dirtyRect == nil {
                    // Acting chunk was asleep — wake it with a full rect so all
                    // its occupied cells are scanned and RNG draws consumed.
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
                    dirtyChunks.remove(chunk)
                    contents.dirtyGeneration = 0
                } else if contents.dirtyRect == nil {
                    contents.dirtyRect = ChunkRect(minX: 0, maxX: Self.chunkWidth - 1,
                                                     minY: 0, maxY: Self.chunkWidth - 1)
                }
            }
        }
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

    private func motionUnchecked(at position: CellPosition) -> MaterialMotionState {
        let (chunkPos, index) = SimulationGrid.locate(position)
        guard let c = chunk(at: chunkPos) else { return .zero }
        return MaterialMotionState(
            velocityYQ8: c.velocityYQ8.storage[index],
            travelRemainderQ8: c.travelRemainderQ8.storage[index]
        )
    }

    /// Moves one cell through verified-empty space. Within a chunk the occupancy and
    /// acting counts cannot change, so the cell is relocated without the generic `set` path.
    private mutating func applyVerticalMove(_ move: MaterialVerticalMove) {
        let (sourceChunk, sourceIndex) = SimulationGrid.locate(move.source)
        let (destinationChunk, destinationIndex) = SimulationGrid.locate(move.destination)
        guard sourceChunk == destinationChunk,
              let c = chunkMutating(at: sourceChunk, create: false) else {
            set(.empty, at: move.source)
            set(move.material, at: move.destination, thermal: move.thermalState)
            setMotionState(move.motion, at: move.destination)
            return
        }
        if isAdvancing { c.lastTouchedTick = tick &+ 1 }
        let thermal = move.thermalState == .zero
            ? MaterialBehavior.forMaterial(move.material).initialThermalState(mode: .deterministic)
            : move.thermalState
        c.cells.write { $0[sourceIndex] = .empty; $0[destinationIndex] = move.material }
        c.thermalStates.write { $0[sourceIndex] = .zero; $0[destinationIndex] = thermal }
        c.velocityYQ8.write { $0[sourceIndex] = 0; $0[destinationIndex] = move.motion.velocityYQ8 }
        c.travelRemainderQ8.write {
            $0[sourceIndex] = 0
            $0[destinationIndex] = move.motion.travelRemainderQ8
        }
        c.actingRows[sourceIndex / Self.chunkWidth] &= ~(UInt64(1) << UInt64(sourceIndex % Self.chunkWidth))
        c.actingRows[destinationIndex / Self.chunkWidth] |= UInt64(1) << UInt64(destinationIndex % Self.chunkWidth)
        markDirty(at: move.source)
        markDirty(at: move.destination)
    }

    mutating func setMotionState(_ state: MaterialMotionState, at position: CellPosition) {
        let (chunkPos, index) = SimulationGrid.locate(position)
        guard let c = chunkMutating(at: chunkPos, create: false) else { return }
        guard c.cells.storage[index] != .empty else { return }
        guard c.velocityYQ8.storage[index] != state.velocityYQ8
                || c.travelRemainderQ8.storage[index] != state.travelRemainderQ8 else { return }
        if isAdvancing { c.lastTouchedTick = tick &+ 1 }
        c.velocityYQ8.write { $0[index] = state.velocityYQ8 }
        c.travelRemainderQ8.write { $0[index] = state.travelRemainderQ8 }
        markDirty(at: position)
    }

    @discardableResult
    mutating func setThermalState(_ state: ThermalCellState, at position: CellPosition) throws -> Bool {
        try SimulationGrid.validate(position)
        guard material(at: position) != .empty else { return false }
        let (chunk, index) = SimulationGrid.locate(position)
        guard let c = chunkMutating(at: chunk, create: true) else { return false }
        c.thermalStates.write { $0[index] = state }
        markDirty(at: position)
        return true
    }

    func thermalUnchecked(at position: CellPosition) -> ThermalCellState {
        let (chunkPos, index) = SimulationGrid.locate(position)
        return chunk(at: chunkPos)?.thermalStates.storage[index] ?? .zero
    }

    mutating func set(_ material: Material, at position: CellPosition,
                      thermal: ThermalCellState = .zero) {
        let (chunkPos, index) = SimulationGrid.locate(position)
        guard let c = chunkMutating(at: chunkPos, create: material != .empty) else { return }
        let previous = c.cells.storage[index]

        // Indestructible guard: no-op if trying to overwrite an indestructible material.
        if previous.isIndestructible {
            return
        }
        // Stamp only during advance (matches old touchedChunksThisTick semantics).
        // Stamps nextTick (in-progress tick) so end-of-tick sleep check compares
        // against `tick` (already advanced) — chunk touched this tick stays awake.
        if isAdvancing {
            c.lastTouchedTick = tick &+ 1
        }

        var newThermal = material == .empty ? .zero : thermal
        if thermal == .zero {
            newThermal = MaterialBehavior.forMaterial(material).initialThermalState(mode: .deterministic)
        }
        c.thermalStates.write { $0[index] = newThermal }
        c.velocityYQ8.write { $0[index] = 0 }
        c.travelRemainderQ8.write { $0[index] = 0 }
        guard previous != material else {
            // Thermal-only write: no material change, but thermal changes wake the chunk.
            markDirty(at: position)
            return
        }
        c.cells.write { $0[index] = material }
        markDirty(at: position)
        if previous == .empty {
            c.occupiedCount += 1
        } else if material == .empty {
            c.occupiedCount -= 1
        }
        // Track acting cell count for sleep eligibility.
        if MaterialBehavior.acts(for: previous) {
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
    /// by one cell in all directions and clamping to chunk bounds. If the expanded
    /// rect touches a chunk edge, the neighbor chunk across that edge is woken
    /// so boundary-crossing activity is simulated next tick; it is published as
    /// dirty only when this write is next to that edge. Chunks
    /// created here are lazy — same allocation discipline as `set()`.
    private mutating func markDirty(at position: CellPosition) {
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
        insertDirty(c, at: chunkPos)

        // Edge wake: if rect touches a chunk boundary, wake the neighbor too.
        // The neighbor's cells did not change, so it is published as dirty only
        // when this write is next to that boundary, not when the accumulated
        // rect reached it through an earlier one.
        let nearMinX = localX <= 1
        let nearMaxX = localX >= Self.chunkWidth - 2
        let nearMinY = localY <= 1
        let nearMaxY = localY >= Self.chunkWidth - 2
        if rect.minX == 0 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunkPos.x - 1, y: chunkPos.y), localX: Self.chunkWidth - 1, localY: localY, publishes: nearMinX)
        }
        if rect.maxX == Self.chunkWidth - 1 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunkPos.x + 1, y: chunkPos.y), localX: 0, localY: localY, publishes: nearMaxX)
        }
        if rect.minY == 0 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunkPos.x, y: chunkPos.y - 1), localX: localX, localY: Self.chunkWidth - 1, publishes: nearMinY)
        }
        if rect.maxY == Self.chunkWidth - 1 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunkPos.x, y: chunkPos.y + 1), localX: localX, localY: 0, publishes: nearMaxY)
        }
        // Diagonal neighbors: wake corner cells of diagonal chunks when the
        // rect touches a corner of this chunk.
        if rect.minX == 0 && rect.minY == 0 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunkPos.x - 1, y: chunkPos.y - 1), localX: Self.chunkWidth - 1, localY: Self.chunkWidth - 1, publishes: nearMinX && nearMinY)
        }
        if rect.maxX == Self.chunkWidth - 1 && rect.minY == 0 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunkPos.x + 1, y: chunkPos.y - 1), localX: 0, localY: Self.chunkWidth - 1, publishes: nearMaxX && nearMinY)
        }
        if rect.minX == 0 && rect.maxY == Self.chunkWidth - 1 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunkPos.x - 1, y: chunkPos.y + 1), localX: Self.chunkWidth - 1, localY: 0, publishes: nearMinX && nearMaxY)
        }
        if rect.maxX == Self.chunkWidth - 1 && rect.maxY == Self.chunkWidth - 1 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunkPos.x + 1, y: chunkPos.y + 1), localX: 0, localY: 0, publishes: nearMaxX && nearMaxY)
        }
    }

    private mutating func insertDirty(_ chunk: SimulationChunk, at position: ChunkPosition) {
        guard chunk.dirtyGeneration != dirtyGeneration else { return }
        chunk.dirtyGeneration = dirtyGeneration
        dirtyChunks.insert(position)
    }

    /// Widens a neighbor chunk's dirty rect at one cell (used for edge wake),
    /// publishing the neighbor only when `publishes` is set.
    /// Does NOT recursively wake further neighbors.
    private mutating func markDirtyEdgeNeighbor(chunk: ChunkPosition, localX: Int, localY: Int,
                                                publishes: Bool) {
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
        if publishes {
            insertDirty(c, at: chunk)
        }
    }

    /// Spawns a new projectile from the given blueprint at the origin toward the target.
    /// Returns the projectile ID if successful.
    public mutating func spawnProjectile(blueprint: ProjectileBlueprint, origin: CellPosition, target: CellPosition, ownerId: UInt64 = 0) -> UInt64 {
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
            ownerId: ownerId,
            flags: blueprint.flags,
            maxRange: blueprint.maxRange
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
    /// Called from CaveRun.advanceCreatures when a creature takes damage (wired by `audio-creature`).
    /// `velocity` is the creature's current velocity (cells/tick), clamped to Int8 range.
    /// `kind` is the creature's species kind for per-species vocal resolution.
    public mutating func emitCreatureHurtAudio(creatureId: UInt64, position: CellPosition, damage: Int, velocity: CellVelocity, kind: Creature.Kind) {
        audioPlayback?.play(.creatureHurt(creatureId: creatureId, position: position, damage: damage, velocity: velocity, kind: kind, tick: self.tick))
    }

    /// Hook: emits a creature death audio event.
    /// Called from CaveRun.advanceCreatures when a creature dies (wired by `audio-creature`).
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

    /// Advances all projectiles for the current tick.
    /// Handles standard projectiles, digging projectiles, and explosive projectiles.
    /// Explosions from projectiles are enqueued to `pendingExplosions` and drained
    /// within the same tick (bounded by maxChainDepth) so gunpowder chains process immediately.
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
                                                damageBonus: entity.damageBonus))
                }
                if let impactCell = impact {
                    impactedEntities.append((entity, impactCell, blueprint))
                } else if entity.lifetimeTicks > 0 && !entity.hasImpacted {
                    stillActive.append(entity)
                }
            } else {
                // Standard projectile (may be explosive, piercing, homing, etc.).
                let ownerId = entity.ownerId
                let isFriendlyCell: (CellPosition) -> Bool = { cell in
                    // Friendly body cell: ownerBodyCells contains it AND ownerId != 0
                    ownerId != 0 && ownerBodyCells.contains(cell)
                }
                if let impactCell = entity.advance(canVisit: canVisit, materialAt: materialAt,
                                                   blueprint: blueprint,
                                                   isFriendlyCell: isFriendlyCell) {
                    impactedEntities.append((entity, impactCell, blueprint))
                } else if entity.lifetimeTicks > 0 && !entity.hasImpacted {
                    stillActive.append(entity)
                }
                // Record the path this tick for creature hit detection.
                if !entity.lastPath.isEmpty {
                    lastProjectilePaths.append((projectileId: entity.id, cells: entity.lastPath,
                                                damageType: blueprint.damageType,
                                                damageBonus: entity.damageBonus))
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
                    power: blueprint.explosionPower
                ))
            }
        }

        projectiles = stillActive

        // Impact handling: explosive projectiles enqueue to pendingExplosions;
        // non-explosive projectiles apply their footprint (if in bounds).
        for (_, impactCell, blueprint) in impactedEntities {
            if blueprint.flags.contains(.explosive) && blueprint.explosionRadius > 0 {
                pendingExplosions.append(ExplosionInput(
                    center: impactCell,
                    radius: blueprint.explosionRadius,
                    power: blueprint.explosionPower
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
        var depth = 0
        var allProjectileFlashCells: [CellPosition] = []
        while !pendingExplosions.isEmpty && depth < maxChainDepth {
            let input = pendingExplosions.removeFirst()
            let result = applyExplosion(
                input: input, tick: tick,
                explodedCells: &localExplodedCells,
                blastCellCount: &localBlastCellCount,
                activeChunks: activeChunks
            )
            allProjectileFlashCells.append(contentsOf: result.blastFlash)
            depth += 1
        }
        moved.formUnion(Array(localExplodedCells))
        return allProjectileFlashCells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    /// Advances all debris particles for the current tick.
    /// Runs after projectiles, before tick publish.
    /// Deposits material on collision or lifetime expiry (conservation invariant:
    /// every spawned particle deposits exactly once, unless all 9 neighborhood
    /// cells are occupied).
    mutating func advanceDebris(tick: UInt64, moved: inout MovedTracker, activeChunks: ChunkRegion?) {
        guard !debris.isEmpty else { return }

        // Per-tick cap: keep lowest IDs for determinism.
        if debris.count > maxDebrisPerTick {
            debris = Array(debris.prefix(maxDebrisPerTick))
        }

        // Material lookup and bounds check closures — avoid capturing self in mutating context
        // by using local copies of the methods.
        // Note: We can't use closures capturing self while also mutating self, so we inline deposit.

        var stillActive: [DebrisParticle] = []
        stillActive.reserveCapacity(debris.count)

        for var particle in debris {
            // Decrement lifetime; if it reaches 0 this tick, particle deposits and dies.
            particle.lifetimeTicks -= 1
            particle.age += 1

            let fromCell = particle.position.cell()

            let newPosition = FixedPoint(
                x: particle.position.x &+ particle.velocity.x,
                y: particle.position.y &+ particle.velocity.y
            )

            if particle.gravityFactor > 0 {
                particle.velocity.y = particle.velocity.y &- Int32(particle.gravityFactor)
            }

            let toCell = newPosition.cell()

            if particle.lifetimeTicks == 0 {
                // Lifetime expiry: deposit at current cell (no movement this tick for deposit target).
                let depositCell = fromCell == toCell ? fromCell : toCell
                // Inline deposit logic
                if isInBounds(depositCell) && material(at: depositCell) == .empty {
                    set(particle.material, at: depositCell)
                    moved.insert(depositCell)
                } else {
                    let neighborOffsets: [(dx: Int, dy: Int)] = [
                        (-1, -1), (0, -1), (1, -1),
                        (-1, 0), (1, 0),
                        (-1, 1), (0, 1), (1, 1)
                    ]
                    for offset in neighborOffsets {
                        let candidate = CellPosition(x: depositCell.x + offset.dx, y: depositCell.y + offset.dy)
                        if isInBounds(candidate) && material(at: candidate) == .empty {
                            set(particle.material, at: candidate)
                            moved.insert(candidate)
                            break
                        }
                    }
                    // Lost if no empty neighbor
                }
                continue
            }

            // Normal movement (lifetime > 0).
            if fromCell == toCell {
                particle.position = newPosition
                stillActive.append(particle)
                continue
            }

            // Bresenham traversal from fromCell (exclusive) to toCell (inclusive),
            // checking each stepped cell for collision. Same algorithm as ProjectileEntity.
            var x = fromCell.x
            var y = fromCell.y
            let dx = abs(toCell.x - fromCell.x)
            let dy = abs(toCell.y - fromCell.y)
            let sx = fromCell.x < toCell.x ? 1 : -1
            let sy = fromCell.y < toCell.y ? 1 : -1
            var err = dx - dy

            var collided = false
            var impactCell = CellPosition(x: 0, y: 0)
            /// Bresenham step cap: `max(dx, dy)` plus a small guard. Beyond this,
            /// the tick must stop rather than spin forever on a pathological trace.
            let stepCap = max(dx, dy) + 4
            var steps = 0

            while true {
                let cell = CellPosition(x: x, y: y)

                steps += 1
                guard steps <= stepCap else {
                    collided = true
                    impactCell = CellPosition(x: x - sx, y: y - sy)
                    break
                }

                if cell != fromCell {
                    if !isInBounds(cell) {
                        collided = true
                        impactCell = CellPosition(x: x - sx, y: y - sy)
                        break
                    }

                    let material = material(at: cell)
                    if material.blocksCharacter {
                        collided = true
                        impactCell = cell
                        break
                    }
                }

                if x == toCell.x && y == toCell.y { break }

                let e2 = 2 * err
                if e2 > -dy { err -= dy; x += sx }
                if e2 < dx  { err += dx; y += sy }
            }

            if collided {
                // Inline deposit logic
                if isInBounds(impactCell) && material(at: impactCell) == .empty {
                    set(particle.material, at: impactCell)
                    moved.insert(impactCell)
                } else {
                    let neighborOffsets: [(dx: Int, dy: Int)] = [
                        (-1, -1), (0, -1), (1, -1),
                        (-1, 0), (1, 0),
                        (-1, 1), (0, 1), (1, 1)
                    ]
                    for offset in neighborOffsets {
                        let candidate = CellPosition(x: impactCell.x + offset.dx, y: impactCell.y + offset.dy)
                        if isInBounds(candidate) && material(at: candidate) == .empty {
                            set(particle.material, at: candidate)
                            moved.insert(candidate)
                            break
                        }
                    }
                    // Lost if no empty neighbor
                }
            } else {
                particle.position = newPosition
                stillActive.append(particle)
            }
        }

        debris = stillActive
    }

    /// Maximum rigid bodies processed per tick (deterministic cap, like debris).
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
    /// Cells within `radius` (Chebyshev distance) of `center` are considered
    /// for destruction in global y-then-x order. Each non-empty cell consumes
    /// one hash-derived RNG draw; it is destroyed when the roll is below the
    /// destruction chance derived from `power` versus the material's hardness.
    /// Destroyed cells become empty; some convert to fire or steam (hot gas).
    /// Flammable neighbors receive heat. Destroyed gunpowder enqueues a chained
    /// explosion (radius 3, power 100) processed after this pass.
    ///
    /// - Parameter input: The explosion parameters.
    /// - Parameter tick: Current tick for deterministic hash.
    /// - Returns: An `ExplosionResult` describing destroyed cells and flash.
    mutating func applyExplosion(input: ExplosionInput, tick: UInt64, explodedCells: inout Set<CellPosition>, blastCellCount: inout Int, activeChunks: ChunkRegion? = nil) -> ExplosionResult {
        var destroyed: [CellPosition] = []
        var blastFlash: Set<CellPosition> = []

        let center = input.center
        let radius = input.radius
        let power = input.power

        // Record damage event for this explosion regardless of destruction.
        // Character-proximity health application is deferred to player-health goal.
        lastExplosionDamage = ExplosionDamageEvent(center: input.center, power: input.power, tick: tick, damageType: .explosive)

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

        // Global y-then-x iteration over the blast bounding box.
        for dy in -radius...radius {
            for dx in -radius...radius {
                let distance = max(abs(dx), abs(dy))
                guard distance <= radius else { continue }

                let pos = CellPosition(x: center.x + dx, y: center.y + dy)
                guard canVisit(pos) else { continue }
                guard explodedCells.insert(pos).inserted else { continue } // Each cell detonates at most once per tick
                guard blastCellCount < maxBlastCellsPerTick else { continue } // Per-tick blast cap

                let cellMaterial = material(at: pos)
                guard cellMaterial != .empty else { continue }

                // Indestructible guard: sanctuary walls cannot be destroyed by explosions.
                if cellMaterial.isIndestructible {
                    continue
                }

                let hardness = MaterialBehavior.forMaterial(cellMaterial).hardness
                guard hardness > 0 else { continue } // hardness 0 = never targeted (empty, fire, steam)

                let destroyChance = max(0, min(100, power - hardness))
                guard destroyChance > 0 else { continue }

                let roll = Int(blastRoll(at: pos, tick: tick, salt: 0x517cc1b727220a95) % 100)
                guard roll < destroyChance else { continue }

                // Determine conversion: fire or steam (hot gas) based on material and a second roll.
                // Fire for flammables and organics; steam for liquids and ice.
                let conversionRoll = Int(blastRoll(at: pos, tick: tick, salt: 0x9a2e8b4f7c3d1a6e) % 100)
                let becomesFire: Bool
                let becomesSteam: Bool
                switch cellMaterial {
                case .pitch, .oil, .blood, .slime, .gunpowder, .sand, .magicLiquid, .corpse:
                    becomesFire = conversionRoll < 30
                    becomesSteam = false
                case .water, .ice, .acid:
                    becomesFire = false
                    becomesSteam = conversionRoll < 40
                case .lava:
                    becomesFire = conversionRoll < 20
                    becomesSteam = conversionRoll < 40 // lava can produce steam
                case .solid, .gold:
                    becomesFire = conversionRoll < 10
                    becomesSteam = false
                default:
                    becomesFire = false
                    becomesSteam = false
                }

                let newMaterial: Material
                if becomesFire {
                    newMaterial = .fire
                } else if becomesSteam {
                    newMaterial = .steam
                } else {
                    newMaterial = .empty
                }

                // Destroy the cell (or convert).
                let newThermal: ThermalCellState
                if newMaterial == .fire {
                    newThermal = FireBehavior.explosionFireThermalState
                } else if newMaterial == .steam {
                    newThermal = SteamBehavior.explosionSteamThermalState
                } else {
                    newThermal = .zero
                }
                set(newMaterial, at: pos, thermal: newThermal)
                destroyed.append(pos)
                blastFlash.insert(pos)
                blastCellCount += 1

                // Spawn debris when cell is destroyed to .empty (not fire/steam conversion).
                if newMaterial == .empty {
                    let roll = blastRoll(at: pos, tick: tick, salt: debrisSpawnSalt)
                    if roll % 100 < debrisSpawnChance && debris.count < maxDebrisPerExplosion {
                        let dx = pos.x - center.x
                        let dy = pos.y - center.y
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
                        // Heating amount scales with power and distance (falloff with Chebyshev distance from blast center)
                        let distFromCenter = max(abs(npos.x - center.x), abs(npos.y - center.y))
                        let falloff = max(1, radius + 1 - distFromCenter)
                        let heatAmount = UInt16(min(Int(UInt16.max), max(0, (power / 2) * falloff)))
                        let currentThermal = thermalUnchecked(at: npos)
                        let heatedThermal = behavior.heated(currentThermal, amount: heatAmount)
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
        var depth = 0

        while !pendingExplosions.isEmpty && depth < maxChainDepth {
            let input = pendingExplosions.removeFirst()
            let result = applyExplosion(input: input, tick: tick, explodedCells: &explodedCells, blastCellCount: &blastCellCount, activeChunks: activeChunks)
            flash.formUnion(result.blastFlash)

            depth += 1
        }

        return Array(flash)
    }
}

// MARK: - Phased material pass

extension Simulation {
    /// A live active chunk with work at tick start, and the state the scan
    /// pass would capture for it.
    private typealias PhasedSource = (position: ChunkPosition, chunk: SimulationChunk,
                                      isActing: Bool, dirtyRect: ChunkRect?)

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
                                                    nextTick: UInt64, characterPosition: CellPosition?) {
        let scratch = phasedScratchForAdvance(workerCount: workerCount)
        let table = scratch.table
        var diagnostics = PhasedChunkTable.Diagnostics()
        var threads = Set<UInt64>()
        for worker in scratch.workers {
            worker.resetReachAudit()
        }

        var sources: [PhasedSource] = []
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
        table.begin(sources: sources.map(\.position))
        let sourceEntries = sources.map { table.addExisting($0.chunk, at: $0.position, writable: true) }

        // First pass: build units for ALL 4 phases, collect them, assign global unitOrdinals
        var allUnitsByPhase: [[PhasedChunkTable.Unit]] = []
        var totalUnits = 0
        for phase in 0..<PhasedChunkTable.phaseCount {
            // Build units for this phase into a temporary array
            let oldUnits = table.units
            table.units.removeAll(keepingCapacity: true)
            buildPhasedUnits(phase: phase, sources: sources, sourceEntries: sourceEntries,
                             table: table, activeChunks: activeChunks)
            let phaseUnits = table.units
            diagnostics.unitsPerPhase[phase] = phaseUnits.count
            totalUnits += phaseUnits.count
            allUnitsByPhase.append(phaseUnits)
            table.units = oldUnits
        }

        // Assign global unitOrdinals across all phases (0..totalUnits-1)
        table.unitOrdinals.removeAll(keepingCapacity: true)
        table.unitOrdinals.reserveCapacity(totalUnits)
        var globalOrdinal = 0
        for phase in 0..<PhasedChunkTable.phaseCount {
            for _ in allUnitsByPhase[phase] {
                table.unitOrdinals.append(globalOrdinal)
                globalOrdinal += 1
            }
        }

        // Second pass: run each phase with its units
        for phase in 0..<PhasedChunkTable.phaseCount {
            let phaseUnits = allUnitsByPhase[phase]
            guard !phaseUnits.isEmpty else { continue }
            table.units = phaseUnits
            table.resolveNeighbourhoods()
            runPhasedWorkers(scratch, tick: nextTick, randomState: tickRandomState, activeChunks: activeChunks, characterPosition: characterPosition)
            for worker in scratch.workers where worker.processedUnitCount > 0 {
                threads.insert(worker.threadID)
            }
            // Do NOT merge after each phase — workers accumulate candidates locally
        }

        // Single global merge after all phases
        mergePhasedWorkers(scratch, nextTick: nextTick)

        diagnostics.provisionalEntryCount = commitPhasedTable(table)
        _ = nextRandom()
        diagnostics.threadCount = threads.count
        diagnostics.maxObservedReach = scratch.workers.map(\.maxObservedReach).max() ?? 0
        scratch.diagnostics = diagnostics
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
            table.addProvisional(at: position)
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
    private func runPhasedWorkers(_ scratch: PhasedScratch, tick: UInt64, randomState: UInt64,
                                  activeChunks: ChunkRegion?, characterPosition: CellPosition?) {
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
                            initialThermalStates: UnsafePointer(table.initialThermalStates),
                            tick: tick,
                            randomState: randomState,
                            activeChunks: activeChunks,
                            auditsReach: auditsReach,
                            characterPosition: characterPosition,
                            audioPlaybackAttached: audioPlayback != nil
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
    /// explosions in (unit, sequence) order. Provisional chunks join the dirty
    /// set only when they are committed.
    private mutating func mergePhasedWorkers(_ scratch: PhasedScratch, nextTick: UInt64) {
        let table = scratch.table
        let workers = scratch.workers
        let width = Self.chunkWidth
        var touched: [Int] = []
        for worker in workers {
            touched.append(contentsOf: worker.touchedEntries)
        }
        touched.sort()
        var previous = -1
        for entryIndex in touched where entryIndex != previous {
            previous = entryIndex
            var occupiedDelta = 0
            var rows: UInt64 = 0
            var delta = ChunkRect(minX: width, maxX: -1, minY: width, maxY: -1)
            for worker in workers {
                let accumulator = worker.accumulators[entryIndex]
                guard accumulator.touched else { continue }
                occupiedDelta += accumulator.occupiedDelta
                rows |= accumulator.touchedRows
                delta.minX = min(delta.minX, accumulator.minX)
                delta.maxX = max(delta.maxX, accumulator.maxX)
                delta.minY = min(delta.minY, accumulator.minY)
                delta.maxY = max(delta.maxY, accumulator.maxY)
            }
            let chunk = table.chunks[entryIndex]
            let entry = table.entries[entryIndex]
            chunk.occupiedCount += occupiedDelta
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
            if entry.access != .provisional {
                insertDirty(chunk, at: entry.position)
            }
            wakePhasedEdgeNeighbours(of: entry.position, delta: delta, table: table)
        }

        var explosions: [PhasedWorker.PendingExplosion] = []
        for worker in workers {
            explosions.append(contentsOf: worker.explosions)
        }
        explosions.sort { ($0.unitOrdinal, $0.sequence) < ($1.unitOrdinal, $1.sequence) }
        pendingExplosions.append(contentsOf: explosions.map(\.input))

        // Merge contact candidates from workers in global unitOrdinal order for deterministic ordering
        if audioPlayback != nil {
            ensureAudioScratch()
            var allCandidates: [(candidate: PhasedWorker.ContactCandidate, unitOrdinal: Int)] = []
            for worker in workers {
                for candidate in worker.contactCandidates {
                    // Use the unitOrdinal from table.unitOrdinals based on candidate's sequence
                    // The worker's candidates have sequence = unitOrdinal << 32 | perUnitCandidateIndex
                    let unitOrdinal = Int(candidate.sequence >> 32)
                    allCandidates.append((candidate, unitOrdinal))
                }
            }
            // Sort by global unitOrdinal, then by perUnitCandidateIndex (already in sequence)
            allCandidates.sort { ($0.unitOrdinal, $0.candidate.sequence) < ($1.unitOrdinal, $1.candidate.sequence) }
            for (candidate, _) in allCandidates {
                let bucket = Bucket16(
                    x: Self.floorDiv16(candidate.position.x),
                    y: Self.floorDiv16(candidate.position.y)
                )
                let mergedCandidate = ContactCandidate(
                    primary: candidate.primary,
                    secondary: candidate.secondary,
                    position: candidate.position,
                    intensity: candidate.intensity,
                    isOneOff: candidate.isOneOff,
                    bucket: bucket,
                    sequence: audioScratch!.contactSequence
                )
                audioScratch!.contactSequence &+= 1
                if candidate.isOneOff {
                    insertContactCandidate(mergedCandidate)
                } else {
                    insertContactCandidateFire(mergedCandidate, bucket: bucket)
                }
            }
        }

        for worker in workers {
            worker.reset()
        }
    }

    /// Edge wake from a merged delta rect: each edge or corner the rect touches
    /// wakes the adjacent strip of the neighbour across it, grown by one and
    /// clamped, without cascading further.
    private mutating func wakePhasedEdgeNeighbours(of position: ChunkPosition, delta: ChunkRect,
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
    /// in storage; skipped when neither has it. A provisional chunk keeps the
    /// rect pending until it is committed.
    private mutating func wakePhasedNeighbour(at position: ChunkPosition, rect: ChunkRect,
                                              table: PhasedChunkTable) {
        let neighbour: SimulationChunk
        let isProvisional: Bool
        if let index = table.index(of: position) {
            neighbour = table.chunks[index]
            isProvisional = table.entries[index].access == .provisional
        } else if let existing = chunk(at: position) {
            neighbour = existing
            isProvisional = false
        } else {
            return
        }
        neighbour.dirtyRect = Self.union(neighbour.dirtyRect, rect)
        if !isProvisional {
            insertDirty(neighbour, at: position)
        }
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
    /// A residency-gated simulation over `worldRect` on the scan schedule,
    /// with nothing resident.
    init(seed: UInt64, streamingWorldRect worldRect: ChunkRegion) {
        self.init(seed: seed, worldRect: worldRect, schedule: .scan)
        streamedResidency = StreamedResidency(worldRect: worldRect)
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
        let chunk = try StreamedResidency.validatedChunk(from: content)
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
        var content: ChunkSnapshot?
        if let live = chunk(at: position) {
            content = ChunkSnapshot(position: position, cells: live.cells, thermalStates: live.thermalStates,
                                    velocityYQ8: live.velocityYQ8, travelRemainderQ8: live.travelRemainderQ8)
            deallocateChunk(at: position)
        }
        let externallyModified = streamedResidency!.markEvicted(position)
        return RemovedChunk(position: position, content: content, externallyModified: externallyModified)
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

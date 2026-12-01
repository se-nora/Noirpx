/// An immutable, complete view of a completed tick.
public struct SimulationSnapshot: Equatable, Sendable {
    public let tick: UInt64
    public let seed: UInt64
    public let randomState: UInt64
    public let chunks: IncrementalChunks
    /// Presentation-only blast flash cells from the completed tick. Excluded from digest.
    public let blastFlash: BlastFlash
    /// Presentation-only projectiles from the completed tick. Excluded from digest.
    public let projectiles: [ProjectileSnapshot]
    /// Presentation-only debris particles from the completed tick. Excluded from digest.
    public let debris: [DebrisParticleSnapshot]
    /// Rigid bodies from the completed tick. Included in digest.
    public let rigidBodies: [RigidBodySnapshot]

    public init(
        tick: UInt64,
        seed: UInt64,
        randomState: UInt64,
        chunks: IncrementalChunks,
        blastFlash: BlastFlash,
        projectiles: [ProjectileSnapshot],
        debris: [DebrisParticleSnapshot],
        rigidBodies: [RigidBodySnapshot]
    ) {
        self.tick = tick
        self.seed = seed
        self.randomState = randomState
        self.chunks = chunks
        self.blastFlash = blastFlash
        self.projectiles = projectiles
        self.debris = debris
        self.rigidBodies = rigidBodies
    }

    /// Convenience initializer for tests: wraps `[ChunkSnapshot]` in `IncrementalChunks`.
    public init(
        tick: UInt64,
        seed: UInt64,
        randomState: UInt64,
        chunks: [ChunkSnapshot],
        blastFlash: BlastFlash,
        projectiles: [ProjectileSnapshot],
        debris: [DebrisParticleSnapshot],
        rigidBodies: [RigidBodySnapshot]
    ) {
        let fullKeys = Set(chunks.map { $0.position })
        let incremental = IncrementalChunks(dirty: chunks, fullKeys: fullKeys, all: chunks)
        self.init(tick: tick, seed: seed, randomState: randomState, chunks: incremental, blastFlash: blastFlash, projectiles: projectiles, debris: debris, rigidBodies: rigidBodies)
    }

    /// Incremental chunk set: dirty chunks + validity keys for all live chunks.
    public struct IncrementalChunks: Sendable, Equatable {
        /// Fresh `ChunkSnapshot` values for dirty chunks only (COW new buffers).
        /// Sorted by (chunkY, chunkX) for deterministic replay.
        public let dirty: [ChunkSnapshot]

        /// Validity set: positions of all active chunks (in-rect + overflow).
        public let fullKeys: Set<ChunkPosition>

        /// Total count of active chunks (= `fullKeys.count`).
        public let allCount: Int

        /// All chunk snapshots (dirty + clean), sorted by (chunkY, chunkX).
        /// Clean chunks share COW buffers with previous snapshot; dirty are fresh.
        internal let all: [ChunkSnapshot]

        /// Fast O(1) lookup by position.
        internal let byPosition: [ChunkPosition: ChunkSnapshot]

        public init(dirty: [ChunkSnapshot], fullKeys: Set<ChunkPosition>, all: [ChunkSnapshot]) {
            // Ensure canonical sort order for all array (y, then x)
            let sortedAll = all.sorted { $0.position.y < $1.position.y || ($0.position.y == $1.position.y && $0.position.x < $1.position.x) }
            // Ensure dirty is also sorted for deterministic replay
            let sortedDirty = dirty.sorted { $0.position.y < $1.position.y || ($0.position.y == $1.position.y && $0.position.x < $1.position.x) }
            // Precondition: fullKeys must match the positions in all
            precondition(fullKeys == Set(sortedAll.map { $0.position }), "fullKeys must equal set of all chunk positions")
            self.dirty = sortedDirty
            self.fullKeys = fullKeys
            self.allCount = fullKeys.count
            self.all = sortedAll
            var dict: [ChunkPosition: ChunkSnapshot] = [:]
            dict.reserveCapacity(sortedAll.count)
            for chunk in sortedAll { dict[chunk.position] = chunk }
            self.byPosition = dict
        }

        /// Materializes all chunks in canonical sort order (y, then x).
        /// Clean chunks share COW buffers; dirty chunks are fresh copies.
        public var fullChunks: [ChunkSnapshot] {
            all
        }

        /// O(1) chunk lookup by position. Returns nil if chunk is not active.
        public func chunk(at position: ChunkPosition) -> ChunkSnapshot? {
            byPosition[position]
        }

        /// Equality compares world-state fields only (fullKeys, allCount, all), ignoring
        /// transient dirty bookkeeping which varies between live and restored snapshots.
        public static func == (lhs: IncrementalChunks, rhs: IncrementalChunks) -> Bool {
            lhs.fullKeys == rhs.fullKeys && lhs.allCount == rhs.allCount && lhs.all == rhs.all
        }
    }

    /// Materializes all chunks in canonical sort order for SaveCodec and tests.
    public var fullChunks: [ChunkSnapshot] {
        chunks.fullChunks
    }

    /// O(1) chunk lookup by position. Returns nil if chunk is not active.
    public func chunk(at position: ChunkPosition) -> ChunkSnapshot? {
        chunks.chunk(at: position)
    }

    public static let digestVersion: UInt64 = 16

    public func material(at position: CellPosition) throws -> Material {
        try SimulationGrid.validate(position)
        let (chunk, index) = SimulationGrid.locate(position)
        return chunks.chunk(at: chunk)?.cells[index] ?? .empty
    }

    public func thermalState(at position: CellPosition) throws -> ThermalCellState {
        try SimulationGrid.validate(position)
        let (chunk, index) = SimulationGrid.locate(position)
        return chunks.chunk(at: chunk)?.thermalStates[index] ?? .zero
    }

    /// FNV-1a over the versioned, canonical completed state; queued commands are excluded.
    public var digest: UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        func appendByte(_ byte: UInt8) {
            hash = (hash ^ UInt64(byte)) &* 0x100000001b3
        }
        func appendWord(_ word: UInt64) {
            for shift in stride(from: 0, to: 64, by: 8) {
                appendByte(UInt8(truncatingIfNeeded: word >> shift))
            }
        }
        appendWord(Self.digestVersion)
        appendWord(seed)
        appendWord(tick)
        appendWord(randomState)
        appendWord(UInt64(chunks.allCount))
        // Iterate fullKeys in canonical sort order (chunkY, chunkX) and fetch each chunk.
        let sortedKeys = chunks.fullKeys.sorted { $0.y < $1.y || ($0.y == $1.y && $0.x < $1.x) }
        for chunkPos in sortedKeys {
            appendWord(UInt64(bitPattern: Int64(chunkPos.x)))
            appendWord(UInt64(bitPattern: Int64(chunkPos.y)))
            guard let chunk = chunks.chunk(at: chunkPos) else { continue }
            for cell in chunk.cells {
                appendByte(cell.rawValue)
            }
            for state in chunk.thermalStates {
                appendByte(UInt8(truncatingIfNeeded: state.heat))
                appendByte(UInt8(truncatingIfNeeded: state.heat >> 8))
                appendByte(state.isBurning ? 1 : 0)
                appendByte(UInt8(truncatingIfNeeded: state.burnElapsed))
                appendByte(UInt8(truncatingIfNeeded: state.burnElapsed >> 8))
                appendByte(UInt8(truncatingIfNeeded: state.fireElapsed))
                appendByte(UInt8(truncatingIfNeeded: state.fireElapsed >> 8))
            }
        }
        // Rigid bodies are included in digest (authoritative state)
        appendWord(UInt64(rigidBodies.count))
        for body in rigidBodies {
            appendWord(UInt64(body.id))
            appendWord(UInt64(bitPattern: Int64(body.width)))
            appendWord(UInt64(bitPattern: Int64(body.height)))
            appendWord(UInt64(bitPattern: Int64(body.position.x)))
            appendWord(UInt64(bitPattern: Int64(body.position.y)))
            appendWord(UInt64(bitPattern: Int64(body.velocity.x)))
            appendWord(UInt64(bitPattern: Int64(body.velocity.y)))
            appendWord(UInt64(bitPattern: Int64(body.angle.x)))
            appendWord(UInt64(bitPattern: Int64(body.angularVelocity.x)))
        }
        return hash
    }
}
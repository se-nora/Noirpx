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
    /// Mean liquid displacement per chunk over the completed tick, one entry per
    /// chunk with a liquid move, sorted by (chunkY, chunkX). Included in digest.
    public let chunkFlows: [ChunkFlowVelocity]
    /// The world's ambient temperature, which empty cells are at. Excluded from
    /// digest: it follows from the level or the world seed.
    let ambientField: AmbientField

    public struct IncrementalChunks: Sendable {
        /// Chunks that changed this tick, fresh copies from live data.
        /// Sorted by (chunkY, chunkX) for deterministic replay.
        public let dirty: [ChunkSnapshot]

        /// Validity set: positions of all active chunks after this tick.
        /// The renderer can use this to know which chunks are currently alive.
        public let fullKeys: Set<ChunkPosition>

        /// Total count of active chunks (fullKeys.count).
        public let allCount: Int

        /// The table behind `all`. Snapshots built by one simulation share it
        /// until that simulation's next build changes an entry; the build then
        /// writes a table no snapshot references, so this one never changes.
        internal let table: SnapshotChunkTable

        /// Internal O(1) lookup: all live chunks by position.
        /// Every entry comes from live chunk storage and shares its buffers
        /// with the previous entry when nothing changed.
        internal var all: [ChunkPosition: ChunkSnapshot] { table.entries }

        public init(dirty: [ChunkSnapshot], fullKeys: Set<ChunkPosition>, allCount: Int, all: [ChunkPosition: ChunkSnapshot]) {
            self.init(dirty: dirty, fullKeys: fullKeys, allCount: allCount, table: SnapshotChunkTable(entries: all))
        }

        internal init(dirty: [ChunkSnapshot], fullKeys: Set<ChunkPosition>, allCount: Int, table: SnapshotChunkTable) {
            self.dirty = dirty
            self.fullKeys = fullKeys
            self.allCount = allCount
            self.table = table
        }

        /// Returns all live chunks as a sorted array (chunkY, then chunkX).
        /// Zero-copy for shared chunks; dirty/new chunks are already in `all`.
        public var fullChunks: [ChunkSnapshot] {
            let all = self.all
            return fullKeys.sorted { $0.y < $1.y || ($0.y == $1.y && $0.x < $1.x) }.compactMap { all[$0] }
        }

        /// O(1) lookup of a chunk by position.
        public func chunk(at position: ChunkPosition) -> ChunkSnapshot? {
            table.entries[position]
        }
    }

    public init(
        tick: UInt64,
        seed: UInt64,
        randomState: UInt64,
        chunks: IncrementalChunks,
        blastFlash: BlastFlash,
        projectiles: [ProjectileSnapshot],
        debris: [DebrisParticleSnapshot],
        rigidBodies: [RigidBodySnapshot],
        chunkFlows: [ChunkFlowVelocity] = []
    ) {
        self.init(
            tick: tick,
            seed: seed,
            randomState: randomState,
            chunks: chunks,
            blastFlash: blastFlash,
            projectiles: projectiles,
            debris: debris,
            rigidBodies: rigidBodies,
            chunkFlows: chunkFlows,
            ambientField: .uniform(0)
        )
    }

    init(
        tick: UInt64,
        seed: UInt64,
        randomState: UInt64,
        chunks: IncrementalChunks,
        blastFlash: BlastFlash,
        projectiles: [ProjectileSnapshot],
        debris: [DebrisParticleSnapshot],
        rigidBodies: [RigidBodySnapshot],
        chunkFlows: [ChunkFlowVelocity],
        ambientField: AmbientField
    ) {
        self.tick = tick
        self.seed = seed
        self.randomState = randomState
        self.chunks = chunks
        self.blastFlash = blastFlash
        self.projectiles = projectiles
        self.debris = debris
        self.rigidBodies = rigidBodies
        self.chunkFlows = chunkFlows
        self.ambientField = ambientField
    }

    // Legacy initializer for tests that still pass [ChunkSnapshot]
    public init(
        tick: UInt64,
        seed: UInt64,
        randomState: UInt64,
        chunks: [ChunkSnapshot],
        blastFlash: BlastFlash,
        projectiles: [ProjectileSnapshot],
        debris: [DebrisParticleSnapshot],
        rigidBodies: [RigidBodySnapshot],
        chunkFlows: [ChunkFlowVelocity] = []
    ) {
        let fullKeys = Set(chunks.map { $0.position })
        var all: [ChunkPosition: ChunkSnapshot] = [:]
        all.reserveCapacity(chunks.count)
        for chunk in chunks { all[chunk.position] = chunk }
        self.init(
            tick: tick,
            seed: seed,
            randomState: randomState,
            chunks: IncrementalChunks(dirty: chunks, fullKeys: fullKeys, allCount: chunks.count, all: all),
            blastFlash: blastFlash,
            projectiles: projectiles,
            debris: debris,
            rigidBodies: rigidBodies,
            chunkFlows: chunkFlows
        )
    }

    /// The first word every snapshot digest hashes. Version 24 hashes each
    /// cell's temperature, latent heat and turn count after its burning flag and
    /// ages (`ThermalCellState.forEachDigestedByte`).
    public static let digestVersion: UInt64 = 24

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

    /// The temperature at `position` in °C: the cell's own, or the ambient
    /// temperature of its tile for an empty cell, which stores none.
    public func temperatureCelsius(at position: CellPosition) throws -> Double {
        guard try material(at: position) == .empty else {
            return try thermalState(at: position).temperatureCelsius
        }
        let (chunk, index) = SimulationGrid.locate(position)
        return ThermalCellState(temperature: ambientField.tileAmbients(of: chunk)[cellIndex: index]).temperatureCelsius
    }

    public func motionState(at position: CellPosition) throws -> MaterialMotionState {
        try SimulationGrid.validate(position)
        let (chunk, index) = SimulationGrid.locate(position)
        guard let snapshot = chunks.chunk(at: chunk) else { return .zero }
        guard snapshot.cells[index] != .empty else { return .zero }
        return MaterialMotionState(
            velocityYQ8: snapshot.velocityYQ8[index],
            travelRemainderQ8: snapshot.travelRemainderQ8[index]
        )
    }

    /// The flow of the liquid at `position`: its chunk's entry in `chunkFlows`
    /// when the cell holds a liquid, zero for any other cell, a chunk without an
    /// entry, or a position outside the world.
    public func liquidVelocity(at position: CellPosition) -> FlowVelocity {
        guard (try? material(at: position))?.isLiquid == true else { return .zero }
        let (chunk, _) = SimulationGrid.locate(position)
        var low = 0
        var high = chunkFlows.count
        while low < high {
            let middle = (low + high) / 2
            let candidate = chunkFlows[middle].position
            if (candidate.y, candidate.x) < (chunk.y, chunk.x) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        guard low < chunkFlows.count, chunkFlows[low].position == chunk else { return .zero }
        return chunkFlows[low].velocity
    }

    /// O(1) lookup of a chunk by position.
    public func chunk(at position: ChunkPosition) -> ChunkSnapshot? {
        chunks.chunk(at: position)
    }

    /// All chunk snapshots in canonical sorted order.
    public var fullChunks: [ChunkSnapshot] {
        chunks.fullChunks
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
        let sortedPositions = chunks.fullKeys.sorted { posA, posB in
            if posA.y != posB.y { return posA.y < posB.y }
            return posA.x < posB.x
        }
        let all = chunks.all
        for pos in sortedPositions {
            guard let chunk = all[pos] else { continue }
            appendWord(UInt64(bitPattern: Int64(pos.x)))
            appendWord(UInt64(bitPattern: Int64(pos.y)))
            for cell in chunk.cells {
                appendByte(cell.rawValue)
            }
            for state in chunk.thermalStates {
                state.forEachDigestedByte(appendByte)
            }
            for index in 0..<chunk.cells.count {
                appendI32(chunk.velocityYQ8[index], to: &hash)
                appendI32(chunk.travelRemainderQ8[index], to: &hash)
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
        return Self.appendChunkFlows(chunkFlows, to: hash)
    }

    /// Folds a flow field into an FNV-1a `hash`: a count word, then per entry in
    /// the given (chunkY, chunkX) order the chunk x and y words and dx, dy as two
    /// little-endian bytes each. The snapshot digest and the persisted save
    /// digests end with this block, so they hash identical bytes.
    static func appendChunkFlows(_ flows: [ChunkFlowVelocity], to hash: UInt64) -> UInt64 {
        var hash = hash
        func appendByte(_ byte: UInt8) {
            hash = (hash ^ UInt64(byte)) &* 0x100000001b3
        }
        func appendWord(_ word: UInt64) {
            for shift in stride(from: 0, to: 64, by: 8) {
                appendByte(UInt8(truncatingIfNeeded: word >> shift))
            }
        }
        func appendComponent(_ component: Int16) {
            let bits = UInt16(bitPattern: component)
            appendByte(UInt8(truncatingIfNeeded: bits))
            appendByte(UInt8(truncatingIfNeeded: bits >> 8))
        }
        appendWord(UInt64(flows.count))
        for flow in flows {
            appendWord(UInt64(bitPattern: Int64(flow.position.x)))
            appendWord(UInt64(bitPattern: Int64(flow.position.y)))
            appendComponent(flow.velocity.dx)
            appendComponent(flow.velocity.dy)
        }
        return hash
    }

    private func appendI32(_ value: Int32, to hash: inout UInt64) {
        for shift in stride(from: 0, to: 32, by: 8) {
            hash = (hash ^ UInt64(UInt8(truncatingIfNeeded: UInt32(bitPattern: value) >> shift))) &* 0x100000001b3
        }
    }
}

// Equatable for IncrementalChunks: compare the `all` dict only (authoritative state)
// dirty, fullKeys, allCount are derived from `all` and thus redundant for equality.
extension SimulationSnapshot.IncrementalChunks: Equatable {
    public static func == (lhs: SimulationSnapshot.IncrementalChunks, rhs: SimulationSnapshot.IncrementalChunks) -> Bool {
        lhs.table === rhs.table || lhs.table.entries == rhs.table.entries
    }
}
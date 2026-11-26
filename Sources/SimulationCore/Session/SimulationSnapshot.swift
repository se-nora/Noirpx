/// An immutable, complete view of a completed tick.
public struct SimulationSnapshot: Equatable, Sendable {
    public let tick: UInt64
    public let seed: UInt64
    public let randomState: UInt64
    public let chunks: [ChunkSnapshot]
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
        chunks: [ChunkSnapshot],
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

    public static let digestVersion: UInt64 = 16

    public func material(at position: CellPosition) throws -> Material {
        try SimulationGrid.validate(position)
        let (chunk, index) = SimulationGrid.locate(position)
        return chunks.first(where: { $0.position == chunk })?.cells[index] ?? .empty
    }

    public func thermalState(at position: CellPosition) throws -> ThermalCellState {
        try SimulationGrid.validate(position)
        let (chunk, index) = SimulationGrid.locate(position)
        return chunks.first(where: { $0.position == chunk })?.thermalStates[index] ?? .zero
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
        appendWord(UInt64(chunks.count))
        for chunk in chunks {
            appendWord(UInt64(bitPattern: Int64(chunk.position.x)))
            appendWord(UInt64(bitPattern: Int64(chunk.position.y)))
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

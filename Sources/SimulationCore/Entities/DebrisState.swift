/// All debris of a simulation: the live particles, the next free id, and the
/// throws the next tick turns into particles.
public struct DebrisState: Equatable, Sendable {
    /// In ascending id order.
    public var particles: [DebrisParticle]
    /// At least 1 and above every particle's id.
    public var nextId: UInt64
    /// In the order the next tick applies them. Their cells are still in the grid.
    public var queuedThrows: [MaterialThrow]

    public init(particles: [DebrisParticle] = [], nextId: UInt64 = 1, queuedThrows: [MaterialThrow] = []) {
        self.particles = particles
        self.nextId = nextId
        self.queuedThrows = queuedThrows
    }

    /// Folds the state into a run digest, one word per value: the particle
    /// count, `nextId`, then per particle its id, material raw value, position
    /// x and y and velocity x and y (Int32 bit patterns, zero-extended),
    /// gravity factor, `lifetimeTicks`, `age` and origin raw value. Only while
    /// throws are queued: their count, then per throw its rectangle's minX,
    /// minY, maxX and maxY (Int64 bit patterns), impulse x and y (Int32 bit
    /// patterns, zero-extended), `cellLimit` and matter raw value.
    func appendDigest(to hash: inout UInt64) {
        hash = fnv1aAppendWord(hash, UInt64(particles.count))
        hash = fnv1aAppendWord(hash, nextId)
        for particle in particles {
            hash = fnv1aAppendWord(hash, particle.id)
            hash = fnv1aAppendWord(hash, UInt64(particle.material.rawValue))
            hash = fnv1aAppendWord(hash, UInt64(UInt32(bitPattern: particle.position.x)))
            hash = fnv1aAppendWord(hash, UInt64(UInt32(bitPattern: particle.position.y)))
            hash = fnv1aAppendWord(hash, UInt64(UInt32(bitPattern: particle.velocity.x)))
            hash = fnv1aAppendWord(hash, UInt64(UInt32(bitPattern: particle.velocity.y)))
            hash = fnv1aAppendWord(hash, UInt64(particle.gravityFactor))
            hash = fnv1aAppendWord(hash, UInt64(particle.lifetimeTicks))
            hash = fnv1aAppendWord(hash, UInt64(particle.age))
            hash = fnv1aAppendWord(hash, UInt64(particle.origin.rawValue))
        }
        guard !queuedThrows.isEmpty else { return }
        hash = fnv1aAppendWord(hash, UInt64(queuedThrows.count))
        for materialThrow in queuedThrows {
            let cells = materialThrow.cells
            for edge in [cells.minX, cells.minY, cells.maxX, cells.maxY] {
                hash = fnv1aAppendWord(hash, UInt64(bitPattern: Int64(edge)))
            }
            hash = fnv1aAppendWord(hash, UInt64(UInt32(bitPattern: materialThrow.impulse.x)))
            hash = fnv1aAppendWord(hash, UInt64(UInt32(bitPattern: materialThrow.impulse.y)))
            hash = fnv1aAppendWord(hash, UInt64(materialThrow.cellLimit))
            hash = fnv1aAppendWord(hash, UInt64(materialThrow.matter.rawValue))
        }
    }

    /// Checks the state for saving or restoring. Returns the id of the first
    /// particle a simulation cannot hold, 0 for more than `maxLiveDebris`
    /// `.explosion` or `maxLiveThrownDebris` `.thrown` particles, a `nextId` of
    /// 0 or throws `Simulation.queueMaterialThrow` cannot have queued, and nil
    /// for a valid state. Valid particles have strictly ascending ids of 1 or
    /// more below `nextId`, carry matter that debris of their origin is made of
    /// at `debrisGravityFactor`, are in a cell `isInsideWorld` accepts, and
    /// either fly (as long as they have aged, no faster than a throw and its
    /// fall make them) or rest on their cell. `isInsideWorld` judges particles
    /// only: a queued rectangle may reach past the world, where a throw finds
    /// no cell, and has to lie inside `Simulation.coordinateBounds`.
    func firstInvalidId(isInsideWorld: (CellPosition) -> Bool) -> UInt64? {
        let thrownCount = particles.reduce(0) { $1.origin == .thrown ? $0 + 1 : $0 }
        guard particles.count - thrownCount <= maxLiveDebris, thrownCount <= maxLiveThrownDebris, nextId >= 1,
              queuedThrows.count <= maxQueuedMaterialThrows,
              queuedThrows.allSatisfy(\.isQueueable) else { return 0 }
        var previousId: UInt64 = 0
        for particle in particles {
            guard particle.id > previousId, particle.id < nextId,
                  particle.isMaterialValid,
                  particle.gravityFactor == debrisGravityFactor,
                  particle.isFlyingValid || particle.isWaitingValid,
                  isInsideWorld(particle.position.cell()) else {
                return particle.id
            }
            previousId = particle.id
        }
        return nil
    }
}

private extension MaterialThrow {
    /// Whether `Simulation.queueMaterialThrow` can have queued this throw.
    var isQueueable: Bool {
        let bounds = Simulation.coordinateBounds
        return cells.minX <= cells.maxX && cells.minY <= cells.maxY
            && [cells.minX, cells.minY, cells.maxX, cells.maxY].allSatisfy(bounds.contains)
            && isWithinLimits
    }
}

private extension DebrisParticle {
    /// Fastest sideways flight (Q8, 2 cells per tick): an explosion's throw,
    /// never raised. A material throw is slower.
    static let maximumVelocityX: Int32 = 512
    /// Fastest vertical flight (Q8): an explosion's 512 downward plus gravity
    /// over a whole flight. A material throw starts upward, well below this.
    static let maximumVelocityY = 512 + Int32(debrisLifetimeTicks) * Int32(debrisGravityFactor)

    var isMaterialValid: Bool {
        switch origin {
        case .explosion: return material != .empty && !material.isIndestructible
        case .thrown: return ThrownMatter.liquid.contains(material) || ThrownMatter.sand.contains(material)
        }
    }

    var isFlyingValid: Bool {
        1...debrisLifetimeTicks ~= lifetimeTicks && age == debrisLifetimeTicks - lifetimeTicks
            && -Self.maximumVelocityX...Self.maximumVelocityX ~= velocity.x
            && -Self.maximumVelocityY...Self.maximumVelocityY ~= velocity.y
    }

    var isWaitingValid: Bool {
        let cell = position.cell()
        return lifetimeTicks == 0 && age <= debrisLifetimeTicks && velocity == .zero
            && position == .fromCells(x: cell.x, y: cell.y)
    }
}

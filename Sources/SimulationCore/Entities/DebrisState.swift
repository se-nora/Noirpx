/// All debris of a simulation: the live particles and the next free id.
public struct DebrisState: Equatable, Sendable {
    /// In ascending id order.
    public var particles: [DebrisParticle]
    /// At least 1 and above every particle's id.
    public var nextId: UInt64

    public init(particles: [DebrisParticle] = [], nextId: UInt64 = 1) {
        self.particles = particles
        self.nextId = nextId
    }

    /// Folds the state into a run digest, one word per value: the particle
    /// count, `nextId`, then per particle its id, material raw value, position
    /// x and y and velocity x and y (Int32 bit patterns, zero-extended),
    /// gravity factor, `lifetimeTicks` and `age`.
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
        }
    }

    /// Checks the state for saving or restoring. Returns the id of the first
    /// particle a simulation cannot hold, 0 for more than `maxLiveDebris`
    /// particles or a `nextId` of 0, and nil for a valid state. Valid
    /// particles have strictly ascending ids of 1 or more below `nextId`,
    /// carry matter that debris is made of at `debrisGravityFactor`, are in a
    /// cell `isInsideWorld` accepts, and either fly (as long as they have aged,
    /// no faster than a throw and its fall make them) or rest on their cell.
    func firstInvalidId(isInsideWorld: (CellPosition) -> Bool) -> UInt64? {
        guard particles.count <= maxLiveDebris, nextId >= 1 else { return 0 }
        var previousId: UInt64 = 0
        for particle in particles {
            guard particle.id > previousId, particle.id < nextId,
                  particle.material != .empty, !particle.material.isIndestructible,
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

private extension DebrisParticle {
    /// Fastest sideways flight (Q8, 2 cells per tick): the throw's, never raised.
    static let maximumVelocityX: Int32 = 512
    /// Fastest vertical flight (Q8): the throw's 512 plus gravity over a
    /// whole flight.
    static let maximumVelocityY = 512 + Int32(debrisLifetimeTicks) * Int32(debrisGravityFactor)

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

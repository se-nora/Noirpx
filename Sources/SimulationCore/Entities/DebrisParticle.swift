import Foundation

/// A ballistic debris particle spawned when an explosion destroys a cell to `.empty`.
///
/// Carries its original `Material` back into the grid exactly once. While
/// `lifetimeTicks` is above 0 it flies; at 0 it waits in its cell, at rest, for
/// an empty cell it can reach. Excluded from `SimulationSnapshot.digest`; run
/// saves carry every particle and the run digests fold it (`DebrisState`).
///
/// Modeled on `ProjectileEntity` (Bresenham traversal, gravity, world-edge stop)
/// but deposits material into the grid instead of applying a spell footprint.
public struct DebrisParticle: Equatable, Sendable {
    public let id: UInt64
    public let material: Material              // original material being carried
    public var position: FixedPoint            // Q8 world position
    public var velocity: FixedPoint            // Q8 velocity
    public let gravityFactor: GravityFactor    // Q8 gravity per tick²
    public var lifetimeTicks: UInt16           // remaining flying ticks, 0 = waiting
    public var age: UInt16 = 0                 // elapsed flying ticks

    public init(id: UInt64,
                material: Material,
                position: FixedPoint,
                velocity: FixedPoint,
                gravityFactor: GravityFactor,
                lifetimeTicks: UInt16) {
        self.id = id
        self.material = material
        self.position = position
        self.velocity = velocity
        self.gravityFactor = gravityFactor
        self.lifetimeTicks = lifetimeTicks
    }

    /// Creates a presentation snapshot from this entity.
    func snapshot() -> DebrisParticleSnapshot {
        DebrisParticleSnapshot(from: self)
    }
}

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

/// Maximum flight time for all debris particles (120 ticks = 2 seconds at 60 Hz).
/// Fixed constant, not configurable per material.
public let debrisLifetimeTicks: UInt16 = 120

/// Default gravity factor for debris (128 = 0.5 cells/tick²).
public let debrisGravityFactor: GravityFactor = 128

/// Explosions throw debris only while fewer particles than this are flying.
/// Waiting particles, and particles held in a frozen or evicted chunk, do not
/// count.
public let maxDebrisPerExplosion: Int = 32

/// Maximum debris particles alive. Explosions throw no debris at this count;
/// live particles are never dropped.
public let maxLiveDebris: Int = 512

/// Row pieces (`DebrisSurfaceSearch`) the waiting searches that find a resting
/// cell may enter per tick. Once reached, no further search starts in that
/// tick; a started one always finishes.
let debrisSearchRowsPerTick = 16_384

/// Salt for deterministic debris spawn hash rolls (distinct from destruction
/// and conversion salts, does not consume the seeded nextRandom() stream).
public let debrisSpawnSalt: UInt64 = 0xdeadbeefcafebabe

/// Spawn chance per destroyed-to-empty cell (percent).
public let debrisSpawnChance: Int = 40

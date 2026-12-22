import Foundation

/// A ballistic debris particle spawned when an explosion destroys a cell to `.empty`.
///
/// Carries its original `Material` back into the grid exactly once. While
/// `lifetimeTicks` is above 0 it flies; at 0 it waits in its cell, at rest, for
/// an empty cell it can reach. Excluded from `SimulationSnapshot.digest`.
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

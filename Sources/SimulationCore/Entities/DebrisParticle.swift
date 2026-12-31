import Foundation

/// A ballistic debris particle: the matter of one cell that an explosion
/// destroyed to `.empty` or a material throw took.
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
    public let origin: DebrisOrigin            // which live limit it counts toward

    public init(id: UInt64,
                material: Material,
                position: FixedPoint,
                velocity: FixedPoint,
                gravityFactor: GravityFactor,
                lifetimeTicks: UInt16,
                origin: DebrisOrigin = .explosion) {
        self.id = id
        self.material = material
        self.position = position
        self.velocity = velocity
        self.gravityFactor = gravityFactor
        self.lifetimeTicks = lifetimeTicks
        self.origin = origin
    }

    /// Creates a presentation snapshot from this entity.
    func snapshot() -> DebrisParticleSnapshot {
        DebrisParticleSnapshot(from: self)
    }
}

/// Maximum flight time for all debris particles (120 ticks = 2 seconds at 60 Hz).
/// Fixed constant, not configurable per material.
public let debrisLifetimeTicks: UInt16 = 120

/// Default gravity factor for debris (128 = 0.5 cells/tick²).
public let debrisGravityFactor: GravityFactor = 128

/// Explosions throw debris only while fewer explosion particles than this are
/// flying. Waiting particles, and particles held in a frozen or evicted chunk,
/// do not count.
public let maxDebrisPerExplosion: Int = 32

/// Maximum `.explosion` particles alive. Explosions throw no debris at this
/// count; live particles are never dropped.
public let maxLiveDebris: Int = 512

/// Maximum `.thrown` particles alive. At this count a throw leaves its cells in
/// the grid. Counted apart from `maxLiveDebris`, so throws never cost an
/// explosion its debris.
public let maxLiveThrownDebris: Int = 64

/// Maximum particles alive of both origins together.
let maxLiveDebrisOfAllOrigins = maxLiveDebris + maxLiveThrownDebris

/// Material throws one tick takes; later ones are ignored.
let maxQueuedMaterialThrows = 4

/// Longest side of a throw's rectangle, in cells.
let maxThrowRectSide = 64

/// Fastest sideways impulse of a throw (Q8). With its jitter a thrown cell
/// stays below the 512 of an explosion.
let maxThrowImpulseX: Int32 = 384

/// Fastest upward impulse of a throw (Q8); throws never point down.
let maxThrowImpulseY: Int32 = 1_024

/// Salt for the velocity jitter of thrown cells (distinct from the explosion
/// salts, does not consume the seeded nextRandom() stream).
let materialThrowSalt: UInt64 = 0x73706c6173685f31

/// How far a thrown cell's temperature may be from the state its material
/// starts in: 20 °C. It lands in that start state, so a warmer cell stays put.
let maximumThrowTemperatureOffset = 20 * 16

/// Row pieces (`DebrisSurfaceSearch`) the waiting searches that find a resting
/// cell may enter per tick. Once reached, no further search starts in that
/// tick; a started one always finishes.
let debrisSearchRowsPerTick = 16_384

/// Salt for deterministic debris spawn hash rolls (distinct from destruction
/// and conversion salts, does not consume the seeded nextRandom() stream).
public let debrisSpawnSalt: UInt64 = 0xdeadbeefcafebabe

/// Spawn chance per destroyed-to-empty cell (percent).
public let debrisSpawnChance: Int = 40

import Foundation

/// A single GPU particle, shared between the Metal particle buffer and the
/// headless CPU fallback. No Metal dependency — safe for SimulationCore.
///
/// Layout matches the Metal `Particle` struct used in particleUpdate/particleVertex
/// shaders (SIMD2<Float>, SIMD4<UInt8>, Float, Float, UInt32, Bool).
public struct Particle: Equatable, Sendable {
    /// World position in cells (sub-cell precision via Float fractional part).
    public var position: SIMD2<Float>
    /// Velocity in cells per tick.
    public var velocity: SIMD2<Float>
    /// RGBA color (0..255 per channel).
    public var color: SIMD4<UInt8>
    /// Size in cells.
    public var size: Float
    /// Remaining lifetime in ticks; particle is dead when <= 0.
    public var lifetime: Float
    /// Elapsed ticks since spawn (for age-based fade/animation).
    public var age: Float
    /// Emitter type index for shader branching and atlas UV selection.
    public var emitterType: UInt32
    /// Gravity in cells/tick² (positive = downward).
    public var gravity: Float
    /// Per-tick velocity multiplier (0..1, 1 = no drag).
    public var drag: Float
    /// Whether the particle is alive (set false by lifetime culling).
    public var alive: Bool

    public init(
        position: SIMD2<Float>,
        velocity: SIMD2<Float>,
        color: SIMD4<UInt8>,
        size: Float,
        lifetime: Float,
        age: Float,
        emitterType: UInt32,
        gravity: Float = 0,
        drag: Float = 1,
        alive: Bool = true
    ) {
        self.position = position
        self.velocity = velocity
        self.color = color
        self.size = size
        self.lifetime = lifetime
        self.age = age
        self.emitterType = emitterType
        self.gravity = gravity
        self.drag = drag
        self.alive = alive
    }
}

/// Deterministic per-emitter, per-particle RNG seed.
/// 32-bit FNV-1a hash matching the paletteHash pattern in FixturePixels for cross-path determinism.
/// Returns 32-bit seed that can be replicated in Metal shaders.
public func particleSeed(spawnTick: UInt64, particleIndex: UInt64) -> UInt32 {
    // 32-bit FNV-1a
    var h: UInt32 = 0x811c9dc5 // FNV-1a 32-bit offset basis
    let prime: UInt32 = 0x01000193
    
    // Mix in spawnTick (32 bits)
    let tickBytes = withUnsafeBytes(of: UInt32(truncatingIfNeeded: spawnTick)) { Array($0) }
    for b in tickBytes {
        h ^= UInt32(b)
        h &*= prime
    }
    
    // Mix in particleIndex (32 bits)
    let indexBytes = withUnsafeBytes(of: UInt32(truncatingIfNeeded: particleIndex)) { Array($0) }
    for b in indexBytes {
        h ^= UInt32(b)
        h &*= prime
    }
    
    return h
}

/// Deterministic float in [0, 1) from a 32-bit seed.
/// Uses SplitMix32-like bit mixing for good distribution.
public func particleRandom01(seed: UInt32) -> Float {
    var x = seed
    x ^= x >> 16
    x &*= 0x7feb352d
    x ^= x >> 15
    x &*= 0x846ca68b
    x ^= x >> 16
    // Convert to float in [0, 1) - 24 bits of mantissa
    return Float(x & 0x00ffffff) / Float(0x01000000)
}

/// Deterministic float in range [min, max) from a 32-bit seed.
public func particleRandomRange(seed: UInt32, min: Float, max: Float) -> Float {
    min + particleRandom01(seed: seed) * (max - min)
}
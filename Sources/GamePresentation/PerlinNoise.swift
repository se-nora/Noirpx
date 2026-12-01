import Foundation
import simd

/// Deterministic seeded xorshift64* RNG.
/// Produces the same sequence given the same seed; no allocations in hot path.
public struct SeededRNG: Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x1234_5678_9ABC_DEF0 : seed
    }

    /// Returns the next 64-bit value.
    public mutating func next() -> UInt64 {
        state ^= state &>> 12
        state ^= state &<< 25
        state ^= state &>> 27
        let x = state &* 0x2545_f491_4ff6_c7bd
        return x
    }

    /// Returns a Float in [0, 1).
    public mutating func nextFloat() -> Float {
        // Scale 64-bit value to [0, 1)
        return Float(next()) / Float(UInt64.max)
    }
}

/// Deterministic 2D Perlin noise.
/// All arithmetic is integer/float on stack; no allocations.
public struct PerlinNoise: Sendable {
    private let permutation: [Int]

    /// Creates a Perlin noise table seeded deterministically.
    /// - Parameter seed: Seed for the permutation table; same seed → same noise.
    public init(seed: UInt64) {
        var rng = SeededRNG(seed: seed)
        var p = Array(0..<256)
        // Fisher-Yates shuffle with seeded RNG
        for i in stride(from: 255, through: 1, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            p.swapAt(i, j)
        }
        // Duplicate to avoid modulo during gradient lookups
        self.permutation = p + p
    }

    /// 2D Perlin noise value in [-1, 1].
    public func noise(x: Float, y: Float) -> Float {
        let X = Int(floor(x)) & 255
        let Y = Int(floor(y)) & 255

        let xf = x - floor(x)
        let yf = y - floor(y)

        let u = fade(xf)
        let v = fade(yf)

        let aa = permutation[permutation[X] + Y]
        let ab = permutation[permutation[X] + Y + 1]
        let ba = permutation[permutation[X + 1] + Y]
        let bb = permutation[permutation[X + 1] + Y + 1]

        let gradAA = grad(hash: aa, x: xf, y: yf)
        let gradBA = grad(hash: ba, x: xf - 1, y: yf)
        let gradAB = grad(hash: ab, x: xf, y: yf - 1)
        let gradBB = grad(hash: bb, x: xf - 1, y: yf - 1)

        let lerpX1 = lerp(a: gradAA, b: gradBA, t: u)
        let lerpX2 = lerp(a: gradAB, b: gradBB, t: u)
        return lerp(a: lerpX1, b: lerpX2, t: v)
    }

    private func fade(_ t: Float) -> Float {
        t * t * t * (t * (t * 6 - 15) + 10)
    }

    private func lerp(a: Float, b: Float, t: Float) -> Float {
        a + t * (b - a)
    }

    private func grad(hash: Int, x: Float, y: Float) -> Float {
        switch hash & 3 {
        case 0: return x + y
        case 1: return -x + y
        case 2: return x - y
        default: return -x - y
        }
    }
}

/// Returns a Perlin noise 2D vector for shake offsets.
/// - Parameters:
///   - seed: Deterministic seed (e.g., run seed).
///   - frameIndex: Monotonic display frame index.
///   - x, y: Noise coordinates (typically frameIndex scaled).
/// - Returns: SIMD2<Float> in [-1, 1]².
public func perlin2D(seed: UInt64, frameIndex: UInt64, x: Float, y: Float) -> SIMD2<Float> {
    var rng = SeededRNG(seed: seed ^ (frameIndex &* 0x9e3779b97f4a7c15))
    let noise = PerlinNoise(seed: UInt64(rng.next()))
    return SIMD2<Float>(noise.noise(x: x, y: y), noise.noise(x: y, y: x))
}

import Foundation
import SimulationCore

/// Deterministic per-event vocal pitch variation for creature hurt and death sounds.
/// Pure function mapping (creatureId, tick, isDeath) → playback rate in
/// [2^(-1/12), 2^(1/12)] (±1 semitone). Uses SplitMix64 seeded from the stable
/// inputs. No Float.random, no wall clock, thread‑safe, no state.
public enum VocalPitchVariation {
    private static let minRate = powf(2.0, -1.0/12.0)
    private static let maxRate = powf(2.0, 1.0/12.0)

    /// Returns a vocal pitch multiplier for a creature vocal event.
    /// - Parameters:
    ///   - creatureId: The unique identifier of the creature.
    ///   - tick: The simulation tick of the event.
    ///   - isDeath: `true` for `.creatureDeath`, `false` for `.creatureHurt`.
    /// - Returns: A rate in [minRate, maxRate] that is deterministic for the same inputs.
    public static func vocalRate(creatureId: UInt64, tick: UInt64, isDeath: Bool) -> Float {
        // Mix the stable inputs in two rounds; provides deterministic variation and may collide.
        var first = SplitMix64(seed: creatureId &* 0x9e3779b97f4a7c15 ^ tick)
        let mixed = first.next()
        var second = SplitMix64(seed: mixed ^ (isDeath ? 0xd1b54a32d192ed03 : 0x9e3779b97f4a7c15))
        let raw = second.next()
        // Uniform [0, 1] (raw / 2^64); max rate is clamped by min/max anyway
        let u = Double(raw) / Double(UInt64.max)
        // Linear interpolation in rate space.
        return minRate + Float(u) * (maxRate - minRate)
    }
}

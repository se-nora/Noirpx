/// Deterministic 64-bit splitmix64 RNG.
///
/// Seeded per-wand from run seed + wand index; never draws from the global
/// simulation RNG (Simulation.randomState), so it cannot diverge the digest
/// or break replay determinism.
public struct SplitMix64: Equatable, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed
    }

    /// Restore full RNG state from a previously saved value.
    public init(restoreState: UInt64) {
        self.state = restoreState
    }

    /// Current internal state (for save/restore serialization).
    public var stateValue: UInt64 { state }

    public mutating func next() -> UInt64 {
        state = state &+ 0x9e3779b97f4a7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        return value ^ (value >> 31)
    }

    public static func == (lhs: SplitMix64, rhs: SplitMix64) -> Bool {
        lhs.state == rhs.state
    }
}

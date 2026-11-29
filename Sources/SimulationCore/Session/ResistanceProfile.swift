/// Per-damage-type resistance multipliers for a species profile.
///
/// Absent entries default to `1.0`; `0.0` means immune; `>1` means weakness.
/// Read-only after construction — dictionary lookups do not allocate.
public struct ResistanceProfile: Equatable, Sendable {
    public let multipliers: [DamageType: Double]

    /// Returns the multiplier for `type` (default `1.0` when absent).
    public func multiplier(for type: DamageType) -> Double {
        multipliers[type] ?? 1.0
    }
}

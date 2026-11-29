/// Creature status effects with durations, sources, and deterministic ticks.
///
/// One slot per status case → max 7 concurrent, no overflow path. Stacking rule:
/// refresh, never stack — reapplying a status sets `remainingTicks = max(old,
/// new)` and `potency = max(old, new)`.
public enum CreatureStatus: UInt8, CaseIterable, Sendable {
    case burning = 0
    case wet = 1
    case frozen = 2
    case poisoned = 3
    case electrified = 4
    case stunned = 5
    case berserk = 6
}
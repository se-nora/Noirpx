/// Result of attempting to start a spell cast.
public enum CastStartResult: Equatable, Sendable {
    case started
    case noActiveSpell
    case onCooldown(ticksRemaining: Int)
    case insufficientMana(required: UInt8, available: UInt8)
}
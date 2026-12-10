/// When a carrier projectile releases its payload spell, set by the
/// `trigger`, `timer`, and `death` modifiers. The payload spawns once per
/// carrier, at the release cell, flying along the carrier's velocity.
public enum PayloadTrigger: Equatable, Sendable {
    /// Releases at the impact cell; a bounce counts as an impact.
    case onImpact
    /// Releases at the carrier's cell once its age reaches the given ticks.
    case afterTicks(UInt16)
    /// Releases where the carrier ends: impact, lifetime expiry, or range expiry.
    case onDeath
}

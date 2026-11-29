/// Result of a status tick, consumed by `Creature.advance` after movement.
public struct StatusTickResult: Equatable, Sendable {
    /// Movement is blocked this tick (frozen or stunned).
    public var movementBlocked: Bool = false
    /// Attack is blocked this tick (frozen).
    public var attackBlocked: Bool = false
    /// Periodic damage by damage type (burning → .fire, poisoned → .poison).
    /// Applied via `applyPeriodicDamage` which skips status side effects.
    public var periodicDamageByType: [DamageType: Int] = [:]
}
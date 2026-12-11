/// Who fired a projectile.
public enum ProjectileOwner: Equatable, Hashable, Sendable {
    /// Test and streamed-world default; never passes through the player's body.
    case world
    case player
    /// `kind` is captured at spawn so damage resolves after the shooter dies.
    case creature(id: UInt64, kind: Creature.Kind)
}

/// Damage event produced by an explosion, listed on `Simulation` for the tick it
/// happens in. `CaveRun` damages creatures by `power`, out to the reach `radius`
/// gives them (`explosionDamageReach`), and the player by `radius`.
public struct ExplosionDamageEvent: Equatable, Sendable {
    public let center: CellPosition
    public let power: Int
    /// Blast radius in cells.
    public let radius: Int
    public let tick: UInt64
    public let damageType: DamageType

    public init(center: CellPosition, power: Int, radius: Int, tick: UInt64, damageType: DamageType = .explosive) {
        self.center = center
        self.power = power
        self.radius = radius
        self.tick = tick
        self.damageType = damageType
    }
}

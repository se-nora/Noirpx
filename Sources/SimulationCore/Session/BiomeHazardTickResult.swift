/// Result of advancing biome hazards one tick.
public struct BiomeHazardTickResult: Sendable {
    /// Hazards that landed this tick and should be removed.
    public var landedRemovalIDs: [UInt64] = []
    /// Player damage events: (hazardID, damageAmount).
    public var playerDamage: [(hazardID: UInt64, damage: Int)] = []
}

/// Result of applying damage through the full pipeline.
public struct DamageResult: Equatable, Sendable {
    public var rawDamage: Int          // damage before resistance/armor
    public var scaledDamage: Int       // damage after resistance multiplier
    public var armorAbsorbed: Int      // damage absorbed by armor (physical only)
    public var healthDamage: Int       // damage actually subtracted from health
    public var immune: Bool            // multiplier was 0 — short-circuited before armor/health
    public var appliedStatus: CreatureStatus?  // status applied as a side effect, if any

    public init(rawDamage: Int, scaledDamage: Int, armorAbsorbed: Int,
                healthDamage: Int, immune: Bool, appliedStatus: CreatureStatus? = nil) {
        self.rawDamage = rawDamage
        self.scaledDamage = scaledDamage
        self.armorAbsorbed = armorAbsorbed
        self.healthDamage = healthDamage
        self.immune = immune
        self.appliedStatus = appliedStatus
    }
}

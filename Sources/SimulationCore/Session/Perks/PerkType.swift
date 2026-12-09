/// A perk type a run can hold.
public enum PerkType: Equatable, Sendable, CaseIterable {
    case fireImmunity
    case extraLevitation
    case maxHealth
    case fasterManaRegen
    case explosionImmunity
    case goldMagnet
    /// Craft during play, not only in a sanctuary. Never offered; saves encode
    /// perks by case index, so new cases go at the end.
    case craftAnywhere

    /// Deterministic description for sorted iteration in reapplyActivePerks.
    public var description: String {
        switch self {
        case .fireImmunity: return "fireImmunity"
        case .extraLevitation: return "extraLevitation"
        case .maxHealth: return "maxHealth"
        case .fasterManaRegen: return "fasterManaRegen"
        case .explosionImmunity: return "explosionImmunity"
        case .goldMagnet: return "goldMagnet"
        case .craftAnywhere: return "craftAnywhere"
        }
    }
}
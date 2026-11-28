/// Damage types that flow through the resistance → armor → health pipeline.
///
/// Raw values are stable wire/digest values; `allCases` order is the canonical
/// iteration order and must not change.
public enum DamageType: UInt8, CaseIterable, Sendable {
    case physical = 0
    case fire = 1
    case acid = 2
    case electric = 3
    case frost = 4
    case explosive = 5
    case poison = 6
}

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

/// Catalog-level defense profiles resolved from `CreatureSpecies.defenseProfile`.
///
/// Mapping in `speciesCatalog`:
///   crawler, scuttler, bounder, skitter, slimeskimmer → `fleshy`
///   basher → `armored`
///   crystalstalker → `mechanical`
///   emberwing → `elemental`
///
/// This remaps two existing `defenseProfile` strings — a defense-schema change,
/// not a roster change.
public enum DefenseProfiles {
    /// All multipliers `1.0`, no armor.
    public static let fleshy = ResistanceProfile(
        multipliers: [:]
    )

    /// physical 0.5, explosive 0.5; base armor 4.
    public static let armored = ResistanceProfile(
        multipliers: [.physical: 0.5, .explosive: 0.5]
    )

    /// poison 0.0 (immune), electric 2.0, physical 0.75; base armor 2.
    public static let mechanical = ResistanceProfile(
        multipliers: [.poison: 0.0, .electric: 2.0, .physical: 0.75]
    )

    /// fire 0.0 (immune), frost 2.0; base armor 0.
    public static let elemental = ResistanceProfile(
        multipliers: [.fire: 0.0, .frost: 2.0]
    )

    /// Base armor points per profile id.
    public static func armor(for profile: String) -> Int {
        switch profile {
        case "armored": return 4
        case "mechanical": return 2
        default: return 0
        }
    }

    /// Resolves a `defenseProfile` string to a `ResistanceProfile`.
    /// Unknown strings fall back to `fleshy`.
    public static func profile(for id: String) -> ResistanceProfile {
        switch id {
        case "fleshy": return fleshy
        case "armored": return armored
        case "mechanical": return mechanical
        case "elemental": return elemental
        default: return fleshy
        }
    }
}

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

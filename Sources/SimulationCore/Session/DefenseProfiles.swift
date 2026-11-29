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

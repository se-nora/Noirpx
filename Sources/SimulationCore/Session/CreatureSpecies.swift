import Foundation

/// A data-driven species catalog entry. Replaces the per-kind `switch kind`
/// metadata methods so adding a species is a catalog entry, not a dozen
/// function edits.
public struct CreatureSpecies: Equatable, Sendable {
    /// Movement mode for the species.
    public enum MovementMode: String, Equatable, Sendable, CaseIterable {
        case ground
        case hopper
        case flyer
        case swimmer
        case climber
        case burrower
    }

    /// Stable catalog key.
    public let id: String
    /// Body width in cells.
    public let width: Int
    /// Body height in cells.
    public let height: Int
    /// Maximum health.
    public let maxHealth: Int
    /// Ticks between movement steps.
    public let moveInterval: Int
    /// Chebyshev radius at which the creature detects the player.
    public let detectionRadius: Int
    /// Chebyshev radius at which the creature loses interest.
    public let loseInterestRadius: Int
    /// Contact damage per tick when attacking.
    public let contactDamage: Int
    /// Ticks between material damage hits.
    public let materialDamageCooldown: Int
    /// Damage from explosion (radius <= 4 from center).
    public let explosionDamage: Int
    /// Damage from a projectile hit.
    public let projectileDamage: Int
    /// Number of blood cells to emit on death.
    public let bloodCellCount: Int
    /// Number of gold nugget cells to drop on death.
    public let goldDropCount: Int
    /// Movement mode for this species.
    public let movementMode: MovementMode
    /// Attack mode identifier (e.g. "contact").
    public let attackMode: String
    /// Defense profile identifier (e.g. "soft", "armored").
    public let defenseProfile: String
    /// Resistance multipliers per damage type, resolved from `defenseProfile`.
    public var resistanceProfile: ResistanceProfile {
        DefenseProfiles.profile(for: defenseProfile)
    }
    /// Base armor points, resolved from `defenseProfile`.
    public var baseArmor: Int {
        DefenseProfiles.armor(for: defenseProfile)
    }
    /// Loot keys dropped on death.
    public let lootTable: [String]
    /// Spawn tags for spawn filtering.
    public let spawnTags: [String]
    /// Rendering color key.
    public let paletteKey: String
}

/// The full species roster. Order is stable; ids are unique.
public let speciesCatalog: [CreatureSpecies] = [
    CreatureSpecies(
        id: "crawler",
        width: 4, height: 3, maxHealth: 3, moveInterval: 6,
        detectionRadius: 30, loseInterestRadius: 45,
        contactDamage: 1, materialDamageCooldown: 30,
        explosionDamage: 2, projectileDamage: 1,
        bloodCellCount: 3, goldDropCount: 5,
        movementMode: .ground, attackMode: "contact",
        defenseProfile: "fleshy", lootTable: ["gold"], spawnTags: ["ground"],
        paletteKey: "creature.crawler"
    ),
    CreatureSpecies(
        id: "basher",
        width: 5, height: 4, maxHealth: 6, moveInterval: 8,
        detectionRadius: 25, loseInterestRadius: 40,
        contactDamage: 2, materialDamageCooldown: 40,
        explosionDamage: 3, projectileDamage: 2,
        bloodCellCount: 5, goldDropCount: 8,
        movementMode: .ground, attackMode: "contact",
        defenseProfile: "armored", lootTable: ["gold"], spawnTags: ["ground"],
        paletteKey: "creature.basher"
    ),
    CreatureSpecies(
        id: "scuttler",
        width: 3, height: 2, maxHealth: 2, moveInterval: 4,
        detectionRadius: 35, loseInterestRadius: 50,
        contactDamage: 1, materialDamageCooldown: 20,
        explosionDamage: 1, projectileDamage: 1,
        bloodCellCount: 2, goldDropCount: 3,
        movementMode: .ground, attackMode: "contact",
        defenseProfile: "fleshy", lootTable: ["gold"], spawnTags: ["ground"],
        paletteKey: "creature.scuttler"
    ),
    /// Bounder: a hopper species that arcs forward over small gaps and ledges.
    CreatureSpecies(
        id: "bounder",
        width: 3, height: 3, maxHealth: 3, moveInterval: 7,
        detectionRadius: 30, loseInterestRadius: 45,
        contactDamage: 1, materialDamageCooldown: 30,
        explosionDamage: 2, projectileDamage: 1,
        bloodCellCount: 3, goldDropCount: 5,
        movementMode: .hopper, attackMode: "contact",
        defenseProfile: "fleshy", lootTable: ["gold"], spawnTags: ["ground"],
        paletteKey: "creature.bounder"
    ),
    /// Skitter: a fast, short hopper that skitters across ledges.
    CreatureSpecies(
        id: "skitter",
        width: 2, height: 2, maxHealth: 2, moveInterval: 5,
        detectionRadius: 28, loseInterestRadius: 42,
        contactDamage: 1, materialDamageCooldown: 25,
        explosionDamage: 2, projectileDamage: 1,
        bloodCellCount: 2, goldDropCount: 4,
        movementMode: .hopper, attackMode: "contact",
        defenseProfile: "fleshy", lootTable: ["gold"], spawnTags: ["ground"],
        paletteKey: "creature.skitter"
    ),
    /// Emberwing: a flyer that hovers near heat sources and drips embers.
    CreatureSpecies(
        id: "emberwing",
        width: 3, height: 3, maxHealth: 4, moveInterval: 8,
        detectionRadius: 40, loseInterestRadius: 60,
        contactDamage: 1, materialDamageCooldown: 20,
        explosionDamage: 1, projectileDamage: 1,
        bloodCellCount: 2, goldDropCount: 4,
        movementMode: .flyer, attackMode: "contact",
        defenseProfile: "elemental", lootTable: ["gold"], spawnTags: ["air", "fire"],
        paletteKey: "creature.emberwing"
    ),
    /// Slimeskimmer: a swimmer that drifts through slime and water.
    CreatureSpecies(
        id: "slimeskimmer",
        width: 3, height: 2, maxHealth: 2, moveInterval: 5,
        detectionRadius: 25, loseInterestRadius: 40,
        contactDamage: 1, materialDamageCooldown: 15,
        explosionDamage: 1, projectileDamage: 1,
        bloodCellCount: 1, goldDropCount: 3,
        movementMode: .swimmer, attackMode: "contact",
        defenseProfile: "fleshy", lootTable: ["gold"], spawnTags: ["liquid", "slime"],
        paletteKey: "creature.slimeskimmer"
    ),
    /// Crystalstalker: a climber that clings to crystal and ice formations.
    CreatureSpecies(
        id: "crystalstalker",
        width: 4, height: 3, maxHealth: 5, moveInterval: 9,
        detectionRadius: 35, loseInterestRadius: 50,
        contactDamage: 2, materialDamageCooldown: 30,
        explosionDamage: 2, projectileDamage: 1,
        bloodCellCount: 3, goldDropCount: 6,
        movementMode: .climber, attackMode: "contact",
        defenseProfile: "mechanical", lootTable: ["gold"], spawnTags: ["solid", "crystal"],
        paletteKey: "creature.crystalstalker"
    ),
]

/// Look up a species by creature kind.
public func species(for kind: Creature.Kind) -> CreatureSpecies {
    switch kind {
    case .crawler:      return speciesCatalog[0]
    case .basher:       return speciesCatalog[1]
    case .scuttler:     return speciesCatalog[2]
    case .bounder:      return speciesCatalog[3]
    case .skitter:      return speciesCatalog[4]
    case .emberwing:    return speciesCatalog[5]
    case .slimeskimmer: return speciesCatalog[6]
    case .crystalstalker: return speciesCatalog[7]
    @unknown default:
        fatalError("Unknown creature kind: \\(kind)")
    }
}

/// Look up a species by catalog id.
public func species(id: String) -> CreatureSpecies? {
    speciesCatalog.first { $0.id == id }
}

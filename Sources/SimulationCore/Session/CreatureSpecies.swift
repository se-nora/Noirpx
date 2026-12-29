import Foundation

/// A data-driven species catalog entry. Replaces the per-kind `switch kind`
/// metadata methods so adding a species is a catalog entry, not a dozen
/// function edits.
public struct CreatureSpecies: Equatable, Sendable {
    /// Split-on-death profile: when a creature of this species dies, it spawns
    /// `childCount` children of `childKind` at deterministic offsets.
    /// Optional; nil means no split behavior.
    public struct SplitProfile: Equatable, Sendable {
        /// The kind of creature to spawn as children.
        public let childKind: Creature.Kind
        /// Number of children to attempt to spawn (cap may yield fewer).
        public let childCount: Int
        /// Static offset table (childCount entries), fixed order, first-valid-wins.
        /// Default is a deterministic clockwise ring around the death cell.
        public let childOffsets: [CellPosition]

        public init(childKind: Creature.Kind, childCount: Int, childOffsets: [CellPosition]) {
            self.childKind = childKind
            self.childCount = childCount
            self.childOffsets = childOffsets
        }

        /// Default clockwise ring offsets around the death cell (radius 1, then 2).
        public static func clockwiseRing(_ count: Int) -> [CellPosition] {
            // Ring 1 (radius 1): top, right, bottom, left
            let ring1: [CellPosition] = [
                CellPosition(x: 0, y: -1),
                CellPosition(x: 1, y: 0),
                CellPosition(x: 0, y: 1),
                CellPosition(x: -1, y: 0),
            ]
            // Ring 2 (radius 2): clockwise from top
            let ring2: [CellPosition] = [
                CellPosition(x: 0, y: -2),
                CellPosition(x: 1, y: -2),
                CellPosition(x: 2, y: -1),
                CellPosition(x: 2, y: 0),
                CellPosition(x: 2, y: 1),
                CellPosition(x: 1, y: 2),
                CellPosition(x: 0, y: 2),
                CellPosition(x: -1, y: 2),
                CellPosition(x: -2, y: 1),
                CellPosition(x: -2, y: 0),
                CellPosition(x: -2, y: -1),
                CellPosition(x: -1, y: -2),
            ]
            var result: [CellPosition] = []
            result.append(contentsOf: ring1)
            result.append(contentsOf: ring2)
            return Array(result.prefix(count))
        }
    }

    /// Summon profile: a living creature of this species calls one creature of
    /// `minionKind` every `intervalTicks` ticks. Optional; nil means the
    /// species summons nothing.
    public struct SummonProfile: Equatable, Sendable {
        /// The kind of creature called.
        public let minionKind: Creature.Kind
        /// Ticks between two attempts, and before the first one.
        public let intervalTicks: Int
        /// Offsets from the summoner's lower-left cell, tried in order.
        public let offsets: [CellPosition]

        public init(minionKind: Creature.Kind, intervalTicks: Int, offsets: [CellPosition]) {
            precondition(intervalTicks >= 1, "a summon interval is at least one tick")
            self.minionKind = minionKind
            self.intervalTicks = intervalTicks
            self.offsets = offsets
        }
    }

    /// Movement mode for the species.
    public enum MovementMode: String, Equatable, Sendable, CaseIterable {
        case ground
        case hopper
        case flyer
        case swimmer
        case climber
        case burrower
    }

    /// Attack mode for the species.

    /// How the species attacks the player (and each other).
    public enum AttackMode: String, Equatable, Sendable, CaseIterable {
        /// Contact damage on body overlap (original crawler behavior).
        case melee
        /// Single aimed projectile at the player, requires LOS, telegraphs.
        case aimedBolt
        /// Spread of three projectiles, requires LOS, telegraphs.
        case burst
        /// Wind-up then high-speed dash, melee damage on impact.
        case chargeDash
        /// Wind-up then explosion at self, kills self, damages terrain.
        case suicideBlast
        /// Stationary aimed bolts, no movement, telegraphs.
        case stationaryTurret
        /// Heals nearby allies, flees from player.
        case allyHealer
        /// Flees when health drops below threshold, no attack.
        case cowardFlee
        /// Casts its own wand at the player, requires LOS, telegraphs, keeps
        /// its distance.
        case caster
    }

    /// The loadout and stats of the wand every creature of a caster species holds.
    public struct WandConfig: Equatable, Sendable {
        /// Recipe blueprint id of each wand slot, in cast order.
        public let slotBlueprintIds: [String]
        public let manaMax: UInt8
        public let manaRegenPerTick: UInt8
        public let castDelayTicks: Int
        public let rechargeTimeTicks: Int
        public let spreadDegrees: Int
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
    /// Player health one bite removes, in hit points (0 = does not bite).
    public let biteHitPoints: Int
    /// Ticks from one bite to the next.
    public let bitePauseTicks: Int
    /// Ticks between material damage hits.
    public let materialDamageCooldown: Int
    /// Damage carried by the species' suicide-blast spawn. A blast damages a
    /// creature by the blast power, within `explosionReachesCreature`.
    public let explosionDamage: Int
    /// Explosion radius in cells (suicideBlast only).
    public let explosionRadius: Int
    /// Explosion power multiplier (suicideBlast only).
    public let explosionPower: Int
    /// Creature health this creature loses when a projectile hits it.
    public let projectileDamage: Int
    /// Player health one of this creature's shots removes, in hit points.
    public let shotHitPoints: Int
    /// Number of `deathFluid` cells emitted on death.
    public let bloodCellCount: Int
    /// Gold amount of the guaranteed gold pickup dropped on death (0 = none).
    public let goldDropCount: Int
    /// Movement mode for this species.
    public let movementMode: MovementMode
    /// How this species attacks.
    public let attackMode: AttackMode
    /// Ticks between attacks (cooldown).
    public let attackCooldown: Int
    /// Telegraph/wind-up ticks before damage lands (>= 3 for ranged/charging).
    public let windUpTicks: Int
    /// Dash distance in cells (chargeDash only).
    public let dashDistance: Int
    /// Projectile blueprint id for ranged modes, nil for contact/healer/coward.
    public let projectileBlueprintId: String?
    /// Heal amount per ally per tick (allyHealer only).
    public let healAmount: Int
    /// Health fraction (0…1) below which a coward flees.
    public let fleeHealthThreshold: Double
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
    /// Weighted loot rolled on death, after the carried flask and guaranteed gold.
    public let lootTable: LootTable
    /// Spawn tags for spawn filtering.
    public let spawnTags: [String]
    /// Rendering color key.
    public let paletteKey: String
    /// Max hardness this species can excavate (0 = cannot dig). Only used for .burrower.
    /// Max hardness this species can excavate (0 = cannot dig). Only used for .burrower.
    public let digPower: Int
    /// Number of segments in the worm body (0 = no segmented body). Only used for .burrower.
    public let segmentCount: Int
    /// Optional split-on-death profile. Nil means this species does not split on death.
    public let splitProfile: SplitProfile?
    /// Material of the `bloodCellCount` fluid cells emitted on death.
    public var deathFluid: Material = .blood
    /// Number of `.corpse` cells left on death.
    public var corpseCellCount: Int = 0
    /// Number of `.bone` gib cells left on death.
    public var boneGibCount: Int = 0
    /// Flask every creature of this species carries and drops on death; nil = none.
    public var carriedFlask: FlaskFill? = nil
    /// Faction whose relations decide who this species fights; nil means no
    /// faction (same kind allied, every other kind hostile).
    public var faction: CreatureFaction? = nil
    /// True when creatures of this species leave the player alone until the
    /// player hurts one of them.
    public var neutralToPlayer = false
    /// The wand creatures of this species cast from (caster only); nil = none.
    public var wandConfig: WandConfig? = nil
    /// Chebyshev center distance below which a caster backs away.
    public var preferredMinimumDistance: Int = 0
    /// Optional summon profile. Nil means this species summons nothing.
    public var summonProfile: SummonProfile? = nil
    /// Creature ticks a creature of this species lives before it dies of age;
    /// nil = no limit. Cave Run gives such a death no kill credit and no loot.
    /// Streamed run gold drops do not filter expired creatures, which has no
    /// effect today: the only species with a lifetime has `goldDropCount` 0.
    public var lifetimeTicks: Int? = nil
}

/// The full species roster. Order is stable; ids are unique.
public let speciesCatalog: [CreatureSpecies] = [
    CreatureSpecies(
        id: "crawler",
        width: 4, height: 3, maxHealth: 3, moveInterval: 6,
        detectionRadius: 30, loseInterestRadius: 45,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 30,
        explosionDamage: 2, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 3, goldDropCount: 5,
        movementMode: .ground, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "fleshy", lootTable: .standard, spawnTags: ["ground"],
        paletteKey: "creature.crawler",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 6, boneGibCount: 2,
        faction: .cavern
    ),
    CreatureSpecies(
        id: "basher",
        width: 5, height: 4, maxHealth: 6, moveInterval: 8,
        detectionRadius: 25, loseInterestRadius: 40,
        biteHitPoints: 14, bitePauseTicks: 30, materialDamageCooldown: 40,
        explosionDamage: 3, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 2, shotHitPoints: 14,
        bloodCellCount: 5, goldDropCount: 8,
        movementMode: .ground, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "armored", lootTable: .standard, spawnTags: ["ground"],
        paletteKey: "creature.basher",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 10, boneGibCount: 4,
        faction: .cavern
    ),
    CreatureSpecies(
        id: "scuttler",
        width: 3, height: 2, maxHealth: 2, moveInterval: 4,
        detectionRadius: 35, loseInterestRadius: 50,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 20,
        explosionDamage: 1, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 2, goldDropCount: 3,
        movementMode: .ground, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "fleshy", lootTable: .standard, spawnTags: ["ground"],
        paletteKey: "creature.scuttler",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 3, boneGibCount: 1,
        faction: .cavern
    ),
    /// Bounder: a hopper species that arcs forward over small gaps and ledges.
    CreatureSpecies(
        id: "bounder",
        width: 3, height: 3, maxHealth: 3, moveInterval: 7,
        detectionRadius: 30, loseInterestRadius: 45,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 30,
        explosionDamage: 2, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 3, goldDropCount: 5,
        movementMode: .hopper, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "fleshy", lootTable: .standard, spawnTags: ["ground"],
        paletteKey: "creature.bounder",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 4, boneGibCount: 1,
        faction: .cavern
    ),
    /// Skitter: a fast, short hopper that skitters across ledges.
    CreatureSpecies(
        id: "skitter",
        width: 2, height: 2, maxHealth: 2, moveInterval: 5,
        detectionRadius: 28, loseInterestRadius: 42,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 25,
        explosionDamage: 2, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 2, goldDropCount: 4,
        movementMode: .hopper, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "fleshy", lootTable: .standard, spawnTags: ["ground"],
        paletteKey: "creature.skitter",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 2, boneGibCount: 0,
        faction: .cavern, neutralToPlayer: true
    ),
    /// Emberwing: a flyer that hovers near heat sources and drips embers.
    CreatureSpecies(
        id: "emberwing",
        width: 3, height: 3, maxHealth: 4, moveInterval: 8,
        detectionRadius: 40, loseInterestRadius: 60,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 20,
        explosionDamage: 1, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 2, goldDropCount: 4,
        movementMode: .flyer, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "elemental",
        lootTable: LootTable(rolls: 1, entries: [
            LootEntry(drop: nil, weight: 6),
            LootEntry(drop: .gold(amount: 3), weight: 3),
            LootEntry(drop: .flask(FlaskFill(material: .oil, cells: 6)), weight: 1),
        ]),
        spawnTags: ["air", "fire"],
        paletteKey: "creature.emberwing",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        deathFluid: .oil, corpseCellCount: 3, boneGibCount: 1,
        faction: .cavern
    ),
    /// Slimeskimmer: a swimmer that drifts through slime and water.
    CreatureSpecies(
        id: "slimeskimmer",
        width: 3, height: 2, maxHealth: 2, moveInterval: 5,
        detectionRadius: 25, loseInterestRadius: 40,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 15,
        explosionDamage: 1, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 4, goldDropCount: 3,
        movementMode: .swimmer, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "fleshy", lootTable: .standard, spawnTags: ["liquid", "slime"],
        paletteKey: "creature.slimeskimmer",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        deathFluid: .slime, corpseCellCount: 2, boneGibCount: 0,
        faction: .cavern
    ),
    /// Crystalstalker: a climber that clings to crystal and ice formations.
    CreatureSpecies(
        id: "crystalstalker",
        width: 4, height: 3, maxHealth: 5, moveInterval: 9,
        detectionRadius: 35, loseInterestRadius: 50,
        biteHitPoints: 14, bitePauseTicks: 30, materialDamageCooldown: 30,
        explosionDamage: 2, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 3, goldDropCount: 6,
        movementMode: .climber, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "mechanical", lootTable: .standard, spawnTags: ["solid", "crystal"],
        paletteKey: "creature.crystalstalker",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 4, boneGibCount: 3,
        faction: .cavern
    ),
    /// Spitling: ranged attacker, fires a single firebolt with wind-up telegraph.
    CreatureSpecies(
        id: "spitling",
        width: 4, height: 4, maxHealth: 4, moveInterval: 6,
        detectionRadius: 40, loseInterestRadius: 60,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 40,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 2, shotHitPoints: 14,
        bloodCellCount: 3, goldDropCount: 5,
        movementMode: .flyer, attackMode: .aimedBolt,
        attackCooldown: 30, windUpTicks: 3, dashDistance: 0,
        projectileBlueprintId: "firebolt", healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .standard, spawnTags: ["air", "fire"],
        paletteKey: "creature.spitling",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 5, boneGibCount: 2,
        faction: .cavern
    ),
    /// Chargershade: wind-up then high-speed dash, melee on impact.
    CreatureSpecies(
        id: "chargeshade",
        width: 4, height: 4, maxHealth: 5, moveInterval: 6,
        detectionRadius: 45, loseInterestRadius: 70,
        biteHitPoints: 14, bitePauseTicks: 30, materialDamageCooldown: 40,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 4, goldDropCount: 6,
        movementMode: .ground, attackMode: .chargeDash,
        attackCooldown: 40, windUpTicks: 4, dashDistance: 12,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .standard, spawnTags: ["ground"],
        paletteKey: "creature.chargeshade",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 5, boneGibCount: 2,
        faction: .cavern
    ),
    /// Burstback: fires three spread projectiles at once.
    CreatureSpecies(
        id: "burstback",
        width: 5, height: 4, maxHealth: 6, moveInterval: 8,
        detectionRadius: 40, loseInterestRadius: 60,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 40,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 4, goldDropCount: 6,
        movementMode: .flyer, attackMode: .burst,
        attackCooldown: 45, windUpTicks: 4, dashDistance: 0,
        projectileBlueprintId: "firebolt", healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .standard, spawnTags: ["air"],
        paletteKey: "creature.burstback",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 5, boneGibCount: 2,
        faction: .cavern
    ),
    /// Turretmoth: stationary aimed bolts, no movement, telegraphs.
    CreatureSpecies(
        id: "turretmoth",
        width: 4, height: 4, maxHealth: 8, moveInterval: 1,
        detectionRadius: 50, loseInterestRadius: 80,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 60,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 2, shotHitPoints: 14,
        bloodCellCount: 3, goldDropCount: 6,
        movementMode: .ground, attackMode: .stationaryTurret,
        attackCooldown: 35, windUpTicks: 4, dashDistance: 0,
        projectileBlueprintId: "firebolt", healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "armored", lootTable: .standard, spawnTags: ["solid"],
        paletteKey: "creature.turretmoth",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 4, boneGibCount: 3,
        faction: .cavern
    ),
    /// Healmender: heals nearby allies, flees from player.
    CreatureSpecies(
        id: "healmender",
        width: 4, height: 4, maxHealth: 3, moveInterval: 6,
        detectionRadius: 40, loseInterestRadius: 60,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 40,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 2, goldDropCount: 3,
        movementMode: .flyer, attackMode: .allyHealer,
        attackCooldown: 20, windUpTicks: 3, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 1, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .standard, spawnTags: ["air"],
        paletteKey: "creature.healmender",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 4, boneGibCount: 1,
        carriedFlask: FlaskFill(material: .water, cells: 8),
        faction: .cavern
    ),
    /// Cowardmite: flees when health drops below threshold, no attack.
    CreatureSpecies(
        id: "cowardmite",
        width: 2, height: 2, maxHealth: 2, moveInterval: 4,
        detectionRadius: 30, loseInterestRadius: 50,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 20,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 1, goldDropCount: 2,
        movementMode: .ground, attackMode: .cowardFlee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.5,
        defenseProfile: "soft", lootTable: .standard, spawnTags: ["ground"],
        paletteKey: "creature.cowardmite",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 2, boneGibCount: 0,
        faction: .cavern
    ),
    /// SuicideGrub: wind-up then explosion at self, kills self, damages terrain.
    CreatureSpecies(
        id: "suicidegrub",
        width: 3, height: 3, maxHealth: 3, moveInterval: 8,
        detectionRadius: 25, loseInterestRadius: 40,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 40,
        explosionDamage: 2, explosionRadius: 4, explosionPower: 130,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 2, goldDropCount: 3,
        movementMode: .ground, attackMode: .suicideBlast,
        attackCooldown: 50, windUpTicks: 4, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .standard, spawnTags: ["ground"],
        paletteKey: "creature.suicidegrub",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 5, boneGibCount: 2,
        faction: .cavern
    ),
    /// SmallWorm: a burrower that tunnels through sand, pitch, ice, gold, gunpowder
    /// but is blocked by `solid` (hardness 90 > digPower 60).
    CreatureSpecies(
        id: "smallworm",
        width: 1, height: 1, maxHealth: 20, moveInterval: 1,
        detectionRadius: 128, loseInterestRadius: 160,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 30,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 0,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 0, goldDropCount: 0,
        movementMode: .burrower, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .none, spawnTags: ["burrower", "soft"],
        paletteKey: "creature.smallWorm",
        digPower: 60, segmentCount: 8,
        splitProfile: nil,
        faction: .cavern
    ),
    /// LargeWorm: a burrower that tunnels through `solid` (hardness 90 <= digPower 90)
    /// but is blocked by `sanctuaryWall` (indestructible) and crystal (hardness 255).
    CreatureSpecies(
        id: "largeworm",
        width: 1, height: 1, maxHealth: 60, moveInterval: 1,
        detectionRadius: 160, loseInterestRadius: 200,
        biteHitPoints: 17, bitePauseTicks: 30, materialDamageCooldown: 30,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 0,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 0, goldDropCount: 0,
        movementMode: .burrower, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .none, spawnTags: ["burrower", "hard"],
        paletteKey: "creature.largeWorm",
        digPower: 90, segmentCount: 20,
        splitProfile: nil,
        faction: .cavern
    ),
    CreatureSpecies(
        id: "broodmaw",
        width: 5, height: 4,
        maxHealth: 8, moveInterval: 8, detectionRadius: 25, loseInterestRadius: 40,
        biteHitPoints: 14, bitePauseTicks: 30, materialDamageCooldown: 30,
        explosionDamage: 0, explosionRadius: 0, explosionPower: 0,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 4, goldDropCount: 6,
        movementMode: .ground, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "standard", lootTable: .none, spawnTags: ["splitter", "ground"],
        paletteKey: "creature.broodmaw",
        digPower: 0, segmentCount: 0,
        splitProfile: CreatureSpecies.SplitProfile(
            childKind: .broodmite,
            childCount: 2,
            childOffsets: [
                CellPosition(x: -3, y: 0),   // Left of parent body
                CellPosition(x: 5, y: 0),    // Right of parent body (parent width=5)
            ]
        ),
        corpseCellCount: 5, boneGibCount: 2,
        faction: .brood
    ),
    CreatureSpecies(
        id: "broodmite",
        width: 3, height: 3,
        maxHealth: 4, moveInterval: 6, detectionRadius: 20, loseInterestRadius: 35,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 20,
        explosionDamage: 0, explosionRadius: 0, explosionPower: 0,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 3, goldDropCount: 4,
        movementMode: .ground, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "standard", lootTable: .none, spawnTags: ["splitter", "ground"],
        paletteKey: "creature.broodmite",
        digPower: 0, segmentCount: 0,
        splitProfile: CreatureSpecies.SplitProfile(
            childKind: .splitling,
            childCount: 2,
            childOffsets: [
                CellPosition(x: -2, y: 0),   // Left of parent body
                CellPosition(x: 3, y: 0),    // Right of parent body (parent width=3)
            ]
        ),
        corpseCellCount: 4, boneGibCount: 1,
        faction: .brood
    ),
    CreatureSpecies(
        id: "splitwing",
        width: 4, height: 3,
        maxHealth: 5, moveInterval: 7, detectionRadius: 30, loseInterestRadius: 45,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 25,
        explosionDamage: 0, explosionRadius: 0, explosionPower: 0,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 3, goldDropCount: 5,
        movementMode: .flyer, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "standard", lootTable: .none, spawnTags: ["splitter", "air"],
        paletteKey: "creature.splitwing",
        digPower: 0, segmentCount: 0,
        splitProfile: CreatureSpecies.SplitProfile(
            childKind: .splitling,
            childCount: 2,
            childOffsets: [
                CellPosition(x: -2, y: 0),   // Left of parent body
                CellPosition(x: 4, y: 0),    // Right of parent body (parent width=4)
            ]
        ),
        corpseCellCount: 5, boneGibCount: 2,
        faction: .brood
    ),
    CreatureSpecies(
        id: "splitling",
        width: 2, height: 2,
        maxHealth: 2, moveInterval: 5, detectionRadius: 15, loseInterestRadius: 25,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 15,
        explosionDamage: 0, explosionRadius: 0, explosionPower: 0,
        projectileDamage: 0, shotHitPoints: 0,
        bloodCellCount: 1, goldDropCount: 2,
        movementMode: .ground, attackMode: .cowardFlee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.5,
        defenseProfile: "soft", lootTable: .none, spawnTags: ["splitter", "ground"],
        paletteKey: "creature.splitling",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 2, boneGibCount: 0,
        faction: .brood
    ),
    /// Hexmage: casts a four-firebolt wand and backs away from a close player.
    CreatureSpecies(
        id: "hexmage",
        width: 4, height: 6, maxHealth: 6, moveInterval: 6,
        detectionRadius: 40, loseInterestRadius: 60,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 40,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 7,
        bloodCellCount: 4, goldDropCount: 6,
        movementMode: .ground, attackMode: .caster,
        attackCooldown: 0, windUpTicks: 8, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .standard, spawnTags: [],
        paletteKey: "creature.hexmage",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 5, boneGibCount: 2,
        faction: .cavern,
        wandConfig: CreatureSpecies.WandConfig(
            slotBlueprintIds: ["firebolt", "firebolt", "firebolt", "firebolt"],
            manaMax: 100, manaRegenPerTick: 1,
            castDelayTicks: 0, rechargeTimeTicks: 0, spreadDegrees: 0
        ),
        preferredMinimumDistance: 16
    ),
    /// Summoner: carries no attack of its own and runs from the player when hurt.
    CreatureSpecies(
        id: "summoner",
        width: 4, height: 4, maxHealth: 8, moveInterval: 8,
        detectionRadius: 40, loseInterestRadius: 60,
        biteHitPoints: 0, bitePauseTicks: 0, materialDamageCooldown: 40,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 0,
        bloodCellCount: 4, goldDropCount: 6,
        movementMode: .ground, attackMode: .cowardFlee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.5,
        defenseProfile: "soft", lootTable: .standard, spawnTags: [],
        paletteKey: "creature.summoner",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 5, boneGibCount: 2,
        faction: .cavern,
        // A 3x2 minion beside the 4x4 body, right side first, then left.
        summonProfile: CreatureSpecies.SummonProfile(
            minionKind: .minion,
            intervalTicks: 180,
            offsets: [
                CellPosition(x: 4, y: 0),
                CellPosition(x: 4, y: -1),
                CellPosition(x: -3, y: -1),
                CellPosition(x: -3, y: 0),
                CellPosition(x: -3, y: 1),
                CellPosition(x: 4, y: 1),
            ]
        )
    ),
    /// Minion: a scuttler-sized walker that bites and drops nothing to collect.
    CreatureSpecies(
        id: "minion",
        width: 3, height: 2, maxHealth: 2, moveInterval: 4,
        detectionRadius: 35, loseInterestRadius: 50,
        biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 20,
        explosionDamage: 0, explosionRadius: 3, explosionPower: 20,
        projectileDamage: 1, shotHitPoints: 0,
        bloodCellCount: 1, goldDropCount: 0,
        movementMode: .ground, attackMode: .melee,
        attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
        projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
        defenseProfile: "soft", lootTable: .none, spawnTags: [],
        paletteKey: "creature.minion",
        digPower: 0, segmentCount: 0,
        splitProfile: nil,
        corpseCellCount: 2, boneGibCount: 0,
        faction: .cavern,
        lifetimeTicks: 600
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
    case .spitling:      return speciesCatalog[8]
    case .chargeshade:   return speciesCatalog[9]
    case .burstback:     return speciesCatalog[10]
    case .turretmoth:    return speciesCatalog[11]
    case .healmender:    return speciesCatalog[12]
    case .cowardmite:    return speciesCatalog[13]
    case .suicidegrub:   return speciesCatalog[14]
    case .smallWorm:     return speciesCatalog[15]
    case .largeWorm:     return speciesCatalog[16]
    case .broodmaw:      return speciesCatalog[17]
    case .broodmite:     return speciesCatalog[18]
    case .splitwing:     return speciesCatalog[19]
    case .splitling:     return speciesCatalog[20]
    case .hexmage:       return speciesCatalog[21]
    case .summoner:      return speciesCatalog[22]
    case .minion:        return speciesCatalog[23]
    @unknown default:
        fatalError("Unknown creature kind: \\(kind)")
    }
}

/// Look up a species by catalog id.
public func species(id: String) -> CreatureSpecies? {
    speciesCatalog.first { $0.id == id }
}

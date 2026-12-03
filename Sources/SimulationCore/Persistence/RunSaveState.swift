/// Complete serialized state for a Cave Run (v4 format).
///
/// Mirrors the v4 wire format field-by-field. All types are `Equatable` + `Sendable`.
/// Canonical traversal orders are enforced by `SaveCodec.encodeRun`/`decodeRun`.
public struct RunSaveState: Equatable, Sendable {
    /// Seed used for world generation and global RNG.
    public let seed: UInt64
    /// Completed simulation tick count.
    public let tick: UInt64
    /// Global simulation RNG state (SplitMix64).
    public let randomState: UInt64
    /// Material digest of the completed world state (FNV-1a over chunks).
    public let storedDigest: UInt64

    // MARK: - World
    /// All live chunks in canonical (y, x) order, non-empty cells only with thermal state.
    public let chunks: [ChunkSnapshot]

    // MARK: - Commands
    /// Future commands grouped by tick, enqueue order preserved within each tick.
    public let commands: [UInt64: [SimulationCommand]]

    // MARK: - Character
    public let characterPosition: CellPosition
    public let characterGrounded: Bool
    public let characterVerticalVelocity: Int
    public let characterVerticalRemainder: Int
    public let characterLastLandingImpactVelocity: Int

    // MARK: - Run Progression
    public let health: UInt8
    public let runGold: UInt32
    public let runKills: UInt32
    public let level: Int
    public let biomeName: String
    public let outcome: CaveRun.Outcome
    public let causeOfDeath: CaveRun.DamageCause?
    public let lastDamageCause: CaveRun.DamageCause?
    public let runStartTick: UInt64
    public let damageProtectionTimer: Int
    public let fallLimit: Int
    public let nextCreatureId: UInt64
    public let maxGlobalExcavations: Int
    public let globalExcavatedCells: Int
    public let wormExcavations: [WormExcavationEntry]

    // MARK: - Perks
    public let activePerks: [PerkType]

    // MARK: - Flask
    public let flaskCapacity: Int
    public let flaskContents: [FlaskContentEntry]  // sorted by material.rawValue

    // MARK: - Wands (loadout)
    public let wands: [WandSaveState]

    // MARK: - Wand Runtime (parallel to wands)
    public let wandRuntimes: [WandController.WandRuntimeState]

    // MARK: - World Metadata
    public let worldWidth: Int
    public let worldHeight: Int
    public let worldSpawn: CellPosition
    public let worldExtentsMinX: Int
    public let worldExtentsMinY: Int
    public let worldExtentsMaxX: Int
    public let worldExtentsMaxY: Int

    // MARK: - Creatures
    public let creatures: [CreatureSaveState]

    // MARK: - Biome Hazards
    public let biomeHazards: [BiomeHazardSaveState]

    // MARK: - Next Hazard ID
    public let nextHazardId: UInt64

    public init(
        seed: UInt64,
        tick: UInt64,
        randomState: UInt64,
        storedDigest: UInt64,
        chunks: [ChunkSnapshot],
        commands: [UInt64: [SimulationCommand]],
        characterPosition: CellPosition,
        characterGrounded: Bool,
        characterVerticalVelocity: Int,
        characterVerticalRemainder: Int,
        characterLastLandingImpactVelocity: Int,
        health: UInt8,
        runGold: UInt32,
        runKills: UInt32,
        level: Int,
        biomeName: String,
        outcome: CaveRun.Outcome,
        causeOfDeath: CaveRun.DamageCause?,
        lastDamageCause: CaveRun.DamageCause?,
        runStartTick: UInt64,
        damageProtectionTimer: Int,
        fallLimit: Int,
        nextCreatureId: UInt64,
        maxGlobalExcavations: Int,
        globalExcavatedCells: Int,
        wormExcavations: [WormExcavationEntry],
        activePerks: [PerkType],
        flaskCapacity: Int,
        flaskContents: [FlaskContentEntry],
        wands: [WandSaveState],
        wandRuntimes: [WandController.WandRuntimeState],
        worldWidth: Int,
        worldHeight: Int,
        worldSpawn: CellPosition,
        worldExtentsMinX: Int,
        worldExtentsMinY: Int,
        worldExtentsMaxX: Int,
        worldExtentsMaxY: Int,
        creatures: [CreatureSaveState],
        biomeHazards: [BiomeHazardSaveState],
        nextHazardId: UInt64
    ) {
        self.seed = seed
        self.tick = tick
        self.randomState = randomState
        self.storedDigest = storedDigest
        self.chunks = chunks
        self.commands = commands
        self.characterPosition = characterPosition
        self.characterGrounded = characterGrounded
        self.characterVerticalVelocity = characterVerticalVelocity
        self.characterVerticalRemainder = characterVerticalRemainder
        self.characterLastLandingImpactVelocity = characterLastLandingImpactVelocity
        self.health = health
        self.runGold = runGold
        self.runKills = runKills
        self.level = level
        self.biomeName = biomeName
        self.outcome = outcome
        self.causeOfDeath = causeOfDeath
        self.lastDamageCause = lastDamageCause
        self.runStartTick = runStartTick
        self.damageProtectionTimer = damageProtectionTimer
        self.fallLimit = fallLimit
        self.nextCreatureId = nextCreatureId
        self.maxGlobalExcavations = maxGlobalExcavations
        self.globalExcavatedCells = globalExcavatedCells
        self.wormExcavations = wormExcavations
        self.activePerks = activePerks
        self.flaskCapacity = flaskCapacity
        self.flaskContents = flaskContents
        self.wands = wands
        self.wandRuntimes = wandRuntimes
        self.worldWidth = worldWidth
        self.worldHeight = worldHeight
        self.worldSpawn = worldSpawn
        self.worldExtentsMinX = worldExtentsMinX
        self.worldExtentsMinY = worldExtentsMinY
        self.worldExtentsMaxX = worldExtentsMaxX
        self.worldExtentsMaxY = worldExtentsMaxY
        self.creatures = creatures
        self.biomeHazards = biomeHazards
        self.nextHazardId = nextHazardId
    }
}

/// Equatable wrapper for worm excavation entries.
public struct WormExcavationEntry: Equatable, Sendable {
    public let creatureId: UInt64
    public let count: Int

    public init(creatureId: UInt64, count: Int) {
        self.creatureId = creatureId
        self.count = count
    }
}

/// Equatable wrapper for flask content entries.
public struct FlaskContentEntry: Equatable, Sendable {
    public let material: Material
    public let count: Int

    public init(material: Material, count: Int) {
        self.material = material
        self.count = count
    }
}

/// Wand loadout state for serialization (immutable blueprint + slot config).
public struct WandSaveState: Equatable, Sendable {
    public let capacity: UInt8
    public let activeSlotIndex: UInt8
    public let castDelayTicks: Int
    public let rechargeTimeTicks: Int
    public let manaMax: UInt8
    public let manaRegenPerTick: UInt8
    public let spreadDegrees: Int
    public let slots: [SpellSaveState?]  // count == capacity, index = slot index

    public init(
        capacity: UInt8,
        activeSlotIndex: UInt8,
        castDelayTicks: Int,
        rechargeTimeTicks: Int,
        manaMax: UInt8,
        manaRegenPerTick: UInt8,
        spreadDegrees: Int,
        slots: [SpellSaveState?]
    ) {
        self.capacity = capacity
        self.activeSlotIndex = activeSlotIndex
        self.castDelayTicks = castDelayTicks
        self.rechargeTimeTicks = rechargeTimeTicks
        self.manaMax = manaMax
        self.manaRegenPerTick = manaRegenPerTick
        self.spreadDegrees = spreadDegrees
        self.slots = slots
    }

    public init(fromWand wand: Wand) {
        self.capacity = UInt8(wand.capacity)
        self.activeSlotIndex = UInt8(wand.activeSlotIndex)
        self.castDelayTicks = wand.castDelayTicks
        self.rechargeTimeTicks = wand.rechargeTimeTicks
        self.manaMax = wand.manaMax
        self.manaRegenPerTick = wand.manaRegenPerTick
        self.spreadDegrees = wand.spreadDegrees
        self.slots = wand.slots.map { spell in
            guard let spell = spell else { return nil }
            return SpellSaveState(
                blueprintId: spell.blueprint.id,
                cooldownRemaining: spell.cooldownRemaining,
                manaReserved: spell.manaReserved,
                modifierApplied: spell.modifierApplied
            )
        }
    }
}

/// Spell state for serialization (blueprint ID + runtime cooldown/mana).
public struct SpellSaveState: Equatable, Sendable {
    public let blueprintId: String
    public let cooldownRemaining: UInt16
    public let manaReserved: UInt8
    public let modifierApplied: Bool

    public init(
        blueprintId: String,
        cooldownRemaining: UInt16,
        manaReserved: UInt8,
        modifierApplied: Bool
    ) {
        self.blueprintId = blueprintId
        self.cooldownRemaining = cooldownRemaining
        self.manaReserved = manaReserved
        self.modifierApplied = modifierApplied
    }
}

/// Creature state for serialization.
public struct CreatureSaveState: Equatable, Sendable {
    public let id: UInt64
    public let kind: Creature.Kind
    public let position: CellPosition
    public let state: Creature.State
    public let direction: Int
    public let health: Int
    public let phase: Int
    public let stateTicks: Int
    public let damageCooldown: Int
    public let armor: Int
    public let statuses: [CreatureStatusEffect?]  // 7 slots in CreatureStatus.allCases order
    public let lastDamageSource: Creature.DamageSource?
    public let hitFlashTicksRemaining: Int
    public let diedThisTick: Bool
    public let movementPhase: Int
    public let attackCooldownRemaining: Int
    public let windUpRemaining: Int
    public let windUpTarget: CellPosition?
    public let chargeDirection: Int?
    public let segmentedBody: SegmentedBodySaveState?
    public let velocityX: Int
    public let velocityY: Int

    public init(
        id: UInt64,
        kind: Creature.Kind,
        position: CellPosition,
        state: Creature.State,
        direction: Int,
        health: Int,
        phase: Int,
        stateTicks: Int,
        damageCooldown: Int,
        armor: Int,
        statuses: [CreatureStatusEffect?],
        lastDamageSource: Creature.DamageSource?,
        hitFlashTicksRemaining: Int,
        diedThisTick: Bool,
        movementPhase: Int,
        attackCooldownRemaining: Int,
        windUpRemaining: Int,
        windUpTarget: CellPosition?,
        chargeDirection: Int?,
        segmentedBody: SegmentedBodySaveState?,
        velocityX: Int,
        velocityY: Int
    ) {
        self.id = id
        self.kind = kind
        self.position = position
        self.state = state
        self.direction = direction
        self.health = health
        self.phase = phase
        self.stateTicks = stateTicks
        self.damageCooldown = damageCooldown
        self.armor = armor
        self.statuses = statuses
        self.lastDamageSource = lastDamageSource
        self.hitFlashTicksRemaining = hitFlashTicksRemaining
        self.diedThisTick = diedThisTick
        self.movementPhase = movementPhase
        self.attackCooldownRemaining = attackCooldownRemaining
        self.windUpRemaining = windUpRemaining
        self.windUpTarget = windUpTarget
        self.chargeDirection = chargeDirection
        self.segmentedBody = segmentedBody
        self.velocityX = velocityX
        self.velocityY = velocityY
    }
}

/// Status effect for serialization.
public struct CreatureStatusEffect: Equatable, Sendable {
    public let status: CreatureStatus
    public let remainingTicks: Int
    public let source: StatusSource
    public let potency: Int

    public init(status: CreatureStatus, remainingTicks: Int, source: StatusSource, potency: Int) {
        self.status = status
        self.remainingTicks = remainingTicks
        self.source = source
        self.potency = potency
    }
}

/// Segmented body (worm) for serialization.
public struct SegmentedBodySaveState: Equatable, Sendable {
    public let segments: [WormSegmentSaveState]
    public let segmentContactDamage: Int

    public init(segments: [WormSegmentSaveState], segmentContactDamage: Int) {
        self.segments = segments
        self.segmentContactDamage = segmentContactDamage
    }
}

/// Worm segment for serialization.
public struct WormSegmentSaveState: Equatable, Sendable {
    public let position: CellPosition
    public let contactDamage: Int

    public init(position: CellPosition, contactDamage: Int) {
        self.position = position
        self.contactDamage = contactDamage
    }
}

/// Biome hazard state for serialization.
public struct BiomeHazardSaveState: Equatable, Sendable {
    public let id: UInt64
    public let kind: BiomeHazard.Kind
    public let position: CellPosition
    public let size: CellPosition
    public let fallSpeed: Int
    public let landed: Bool
    public let stepAccumulator: Int
    public let damage: Int

    public init(
        id: UInt64,
        kind: BiomeHazard.Kind,
        position: CellPosition,
        size: CellPosition,
        fallSpeed: Int,
        landed: Bool,
        stepAccumulator: Int,
        damage: Int
    ) {
        self.id = id
        self.kind = kind
        self.position = position
        self.size = size
        self.fallSpeed = fallSpeed
        self.landed = landed
        self.stepAccumulator = stepAccumulator
        self.damage = damage
    }
}
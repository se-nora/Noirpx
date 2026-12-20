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
    public let bitePauseRemaining: Int
    public let windUpRemaining: Int
    public let windUpTarget: CellPosition?
    public let chargeDirection: Int?
    public let segmentedBody: SegmentedBodySaveState?
    public let velocityX: Int
    public let velocityY: Int
    /// Id of the creature that leads this one's pack; nil outside a pack.
    public internal(set) var packId: UInt64?
    /// Whether the player's hit turned this creature hostile to the player.
    public internal(set) var provoked: Bool
    /// Id of the creature this one keeps fighting; nil without a lock.
    public internal(set) var lockedTargetId: UInt64?

    /// Whether any relation field differs from its default; only such
    /// creatures appear in the save's creature-relations block.
    var hasRelationState: Bool {
        packId != nil || provoked || lockedTargetId != nil
    }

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
        bitePauseRemaining: Int,
        windUpRemaining: Int,
        windUpTarget: CellPosition?,
        chargeDirection: Int?,
        segmentedBody: SegmentedBodySaveState?,
        velocityX: Int,
        velocityY: Int,
        packId: UInt64? = nil,
        provoked: Bool = false,
        lockedTargetId: UInt64? = nil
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
        self.bitePauseRemaining = bitePauseRemaining
        self.windUpRemaining = windUpRemaining
        self.windUpTarget = windUpTarget
        self.chargeDirection = chargeDirection
        self.segmentedBody = segmentedBody
        self.velocityX = velocityX
        self.velocityY = velocityY
        self.packId = packId
        self.provoked = provoked
        self.lockedTargetId = lockedTargetId
    }
}

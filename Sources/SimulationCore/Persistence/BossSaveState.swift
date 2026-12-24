/// The boss encounter of a saved run. The saved arena is the one the saved cells
/// hold, whatever the generator places today. Projectiles are not saved, and
/// neither are the ones the boss remembers.
public struct BossSaveState: Equatable, Sendable {
    public let arena: BossArena
    public let status: BossEncounter.Status
    public let health: Int
    /// Bottom-left cell of the boss body.
    public let position: CellPosition
    public let stage: BossEncounter.Stage
    public let stageTicksRemaining: Int
    public let patternIndex: Int
    public let target: CellPosition?
    public let hitFlashTicksRemaining: Int
    public let addIds: [UInt64]
    public let rewardPickupIds: [UInt64]

    public init(
        arena: BossArena,
        status: BossEncounter.Status,
        health: Int,
        position: CellPosition,
        stage: BossEncounter.Stage,
        stageTicksRemaining: Int,
        patternIndex: Int,
        target: CellPosition?,
        hitFlashTicksRemaining: Int,
        addIds: [UInt64],
        rewardPickupIds: [UInt64]
    ) {
        self.arena = arena
        self.status = status
        self.health = health
        self.position = position
        self.stage = stage
        self.stageTicksRemaining = stageTicksRemaining
        self.patternIndex = patternIndex
        self.target = target
        self.hitFlashTicksRemaining = hitFlashTicksRemaining
        self.addIds = addIds
        self.rewardPickupIds = rewardPickupIds
    }

    init(_ encounter: BossEncounter) {
        self.init(arena: encounter.arena, status: encounter.status, health: encounter.health,
                  position: encounter.position, stage: encounter.stage,
                  stageTicksRemaining: encounter.stageTicksRemaining, patternIndex: encounter.patternIndex,
                  target: encounter.target, hitFlashTicksRemaining: encounter.hitFlashTicksRemaining,
                  addIds: encounter.addIds, rewardPickupIds: encounter.rewardPickupIds)
    }

    /// The encounter these values describe, once `RunSaveState.validateBoss` accepted them.
    var encounter: BossEncounter {
        BossEncounter(arena: arena, status: status, health: health, position: position, stage: stage,
                      stageTicksRemaining: stageTicksRemaining, patternIndex: patternIndex, target: target,
                      hitFlashTicksRemaining: hitFlashTicksRemaining, addIds: addIds,
                      rewardPickupIds: rewardPickupIds)
    }
}

extension RunSaveState {
    /// Fails closed on a boss no live run can hold between two ticks. A run
    /// without one is always valid: levels saved before the boss existed load
    /// without it. Shared by `SaveCodec` encode and decode and `CaveRun.restore`,
    /// which also checks the door (`validateBossDoor`).
    func validateBoss() throws {
        guard let boss else { return }
        func require(_ condition: Bool, _ field: SaveField) throws {
            guard condition else { throw SaveError.invalidGameplayField(field) }
        }
        try require(sanctuary == nil, .bossSanctuary)

        let outer = boss.arena.outerRect
        try require(CaveRun.requiresBossArena(level: level, width: worldWidth, height: worldHeight,
                                              modifiers: modifiers)
                        && outer.minX >= worldExtentsMinX && outer.maxX <= worldExtentsMaxX
                        && outer.minY >= worldExtentsMinY && outer.maxY <= worldExtentsMaxY
                        && outer.minY == worldExtentsMinY + worldHeight / 16 - BossArena.wallThickness,
                    .bossArena)

        let healthRange: ClosedRange<Int>
        switch boss.status {
        case .dormant: healthRange = BossEncounter.maxHealth...BossEncounter.maxHealth
        case .engaged: healthRange = 1...BossEncounter.maxHealth
        case .defeated: healthRange = 0...0
        }
        try require(healthRange.contains(boss.health), .bossHealth)

        // The boss only ever drifts sideways, and only in the fight.
        let isEngaged = boss.status == .engaged
        let home = boss.arena.bossHome
        let interior = boss.arena.interiorRect
        try require(boss.position.y == home.y && boss.position.x >= interior.minX
                        && boss.position.x + BossArena.bossBodyWidth - 1 <= interior.maxX
                        && (boss.status != .dormant || boss.position == home),
                    .bossPosition)

        let pattern = BossEncounter.pattern(phase: boss.encounter.phase)
        try require(isEngaged ? pattern.indices.contains(boss.patternIndex) : boss.patternIndex == 0,
                    .bossPatternIndex)

        let longestStage: Int
        switch boss.stage {
        case .recover:
            longestStage = BossEncounter.phaseChangeRecoverTicks
        case .windup(let kind):
            try require(isEngaged && pattern[boss.patternIndex] == kind, .bossStage)
            longestStage = kind.windupTicks
        case .strike(let kind):
            // A summon has no strike to save: it recovers on the tick it lands.
            try require(isEngaged && pattern[boss.patternIndex] == kind && kind.strikeTicks > 0, .bossStage)
            longestStage = kind.strikeTicks
        }
        let stageTicksRange: ClosedRange<Int>
        switch boss.status {
        case .dormant: stageTicksRange = longestStage...longestStage
        case .engaged: stageTicksRange = 1...longestStage
        case .defeated: stageTicksRange = 0...0
        }
        try require(stageTicksRange.contains(boss.stageTicksRemaining), .bossStageTicks)

        if let target = boss.target {
            try require(boss.stage != .recover
                            && target.x >= worldExtentsMinX && target.x <= worldExtentsMaxX
                            && target.y >= worldExtentsMinY && target.y <= worldExtentsMaxY,
                        .bossTarget)
        } else {
            try require(boss.stage == .recover, .bossTarget)
        }
        try require((0...(isEngaged ? Creature.hitFlashDurationTicks : 0)).contains(boss.hitFlashTicksRemaining),
                    .bossHitFlash)

        func isAscending(_ ids: [UInt64]) -> Bool {
            zip(ids, ids.dropFirst()).allSatisfy(<)
        }
        // A dead add stays listed until the boss's next tick.
        let creatureIds = Set(creatures.map(\.id))
        try require(boss.addIds.count <= (isEngaged ? BossEncounter.maxAdds : 0)
                        && isAscending(boss.addIds) && boss.addIds.allSatisfy(creatureIds.contains),
                    .bossAddIds)
        let pickupIds = Set(pickups.map(\.id))
        try require(boss.rewardPickupIds.count <= (boss.status == .defeated ? CaveRun.bossRewardDrops.count : 0)
                        && isAscending(boss.rewardPickupIds) && boss.rewardPickupIds.allSatisfy(pickupIds.contains),
                    .bossRewardIds)
    }

    /// Fails closed on a fight whose door is not walled up: engaging closes it for good.
    func validateBossDoor(material: (CellPosition) -> Material) throws {
        guard let boss, boss.status != .dormant else { return }
        guard boss.arena.doorCells.allSatisfy({ material($0) == .sanctuaryWall }) else {
            throw SaveError.invalidGameplayField(.bossDoor)
        }
    }
}

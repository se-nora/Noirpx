/// The fight in a boss arena: a pure state machine without randomness. Once per
/// tick `advance(_:)` takes what the world did to the boss and returns what the
/// boss does to the world. The owner of the world carries that out, stores the
/// ids of what it spawned in `addIds` and `rewardPickupIds`, and spawns nothing
/// on its own.
public struct BossEncounter: Equatable, Sendable {
    public enum Status: UInt8, CaseIterable, Sendable {
        /// Waiting for the player's whole body to enter; nothing hurts the boss.
        case dormant = 0
        case engaged = 1
        case defeated = 2
    }

    public enum AttackKind: UInt8, CaseIterable, Sendable {
        case shardBurst = 0
        case prismBeam = 1
        case floorEruption = 2
        case summon = 3

        /// Ticks the danger area shows before the attack lands.
        public var windupTicks: Int {
            switch self {
            case .shardBurst: return 36
            case .prismBeam: return 48
            case .floorEruption: return 60
            case .summon: return 40
            }
        }

        /// Ticks the attack stays visible after it lands, the landing tick
        /// included. A summon goes straight back to recovering.
        public var strikeTicks: Int {
            switch self {
            case .shardBurst: return 6
            case .prismBeam: return 8
            case .floorEruption: return 10
            case .summon: return 0
            }
        }

        /// Hit points a player inside the danger area loses.
        public var damage: Int {
            switch self {
            case .shardBurst: return 12
            case .prismBeam: return 16
            case .floorEruption: return 20
            case .summon: return 0
            }
        }
    }

    public enum Stage: Equatable, Sendable {
        case recover
        case windup(AttackKind)
        case strike(AttackKind)
    }

    /// What happened in the world this tick, after the character moved.
    struct TickInput {
        /// A projectile's path of this tick.
        struct Shot {
            var projectileId: UInt64
            var cells: [CellPosition]
            var damageBonus: Int
            var owner: ProjectileOwner
        }

        /// Bottom-left cell of the player's body.
        var bodyOrigin: CellPosition
        /// Doubles the damage of the player's shots.
        var glassCannon = false
        var shots: [Shot] = []
        var blasts: [ExplosionDamageEvent] = []
        /// Projectiles still in flight after this tick.
        var liveProjectileIds: Set<UInt64> = []
        /// Creatures that are alive; ids that are no adds are ignored.
        var livingCreatureIds: Set<UInt64> = []
    }

    struct SummonRequest: Equatable {
        /// How many adds to spawn at most.
        var count: Int
        /// Bottom-left cells to try, in order.
        var spots: [CellPosition]
    }

    /// What the owner of the world has to carry out this tick.
    struct TickResult: Equatable {
        /// The fight started: the door has to close.
        var didEngage = false
        /// The boss died: the reward has to drop.
        var didDefeat = false
        /// Hit points the player loses.
        var playerDamage = 0
        var summon: SummonRequest?
        /// Adds that died, and after a defeat all the others: to be removed.
        var dismissedAddIds: Set<UInt64> = []
    }

    public static let displayName = "Facet Regent"
    public static let maxHealth = 240
    /// Most adds alive at a time.
    public static let maxAdds = 3
    static let addsPerSummon = 2
    /// Hit points a shot takes before its damage bonus.
    static let shotDamage = 8
    /// Recovery at the start of the fight and after a phase change, which is
    /// also the longest one.
    static let phaseChangeRecoverTicks = 60
    /// Recovering, the boss drifts one cell every this many ticks.
    static let ticksPerMove = 2

    private static let burstSide = 17
    private static let beamHeight = 7
    private static let eruptionColumnWidth = 12
    private static let eruptionColumnSpacing = 24
    private static let eruptionHeight = 20

    public let arena: BossArena
    public private(set) var status: Status
    public private(set) var health: Int
    /// Bottom-left cell of the boss body.
    public private(set) var position: CellPosition
    public private(set) var stage: Stage
    /// Ticks until the stage ends, counting down from its full length on the
    /// tick it starts. Zero once defeated.
    public private(set) var stageTicksRemaining: Int
    /// Index of the current attack in the phase's pattern; while recovering,
    /// of the next one.
    public private(set) var patternIndex: Int
    /// The player's body origin when the current windup started; nil while
    /// recovering.
    public private(set) var target: CellPosition?
    public private(set) var hitFlashTicksRemaining: Int
    /// Summoned creatures still in the world, in ascending order.
    public internal(set) var addIds: [UInt64]
    /// The reward pickups dropped on defeat.
    public internal(set) var rewardPickupIds: [UInt64]
    /// Projectiles in flight that already hit the boss, in the order they did.
    private(set) var hitProjectileIds: [UInt64] = []

    /// The untouched encounter of a new arena.
    public init(arena: BossArena) {
        self.init(arena: arena, status: .dormant, health: Self.maxHealth, position: arena.bossHome,
                  stage: .recover, stageTicksRemaining: Self.phaseChangeRecoverTicks, patternIndex: 0,
                  target: nil, hitFlashTicksRemaining: 0, addIds: [], rewardPickupIds: [])
    }

    /// Rebuilds an encounter from its published values, which the caller has
    /// validated. Projectiles in flight are forgotten.
    init(arena: BossArena, status: Status, health: Int, position: CellPosition, stage: Stage,
         stageTicksRemaining: Int, patternIndex: Int, target: CellPosition?, hitFlashTicksRemaining: Int,
         addIds: [UInt64], rewardPickupIds: [UInt64]) {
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

    /// 1 to 3, by the health left: the second phase starts at two thirds, the
    /// third at one third.
    public var phase: Int {
        if health * 3 > Self.maxHealth * 2 { return 1 }
        return health * 3 > Self.maxHealth ? 2 : 3
    }

    /// The attacks a phase repeats, in order.
    static func pattern(phase: Int) -> [AttackKind] {
        switch phase {
        case 1: return [.shardBurst]
        case 2: return [.prismBeam, .shardBurst, .summon]
        default: return [.floorEruption, .prismBeam, .summon, .shardBurst]
        }
    }

    /// Ticks between two attacks of a phase.
    static func recoverTicks(phase: Int) -> Int {
        switch phase {
        case 1: return 60
        case 2: return 45
        default: return 30
        }
    }

    /// The cells of the boss body.
    public var bodyRect: CellRect {
        CellRect(minX: position.x, minY: position.y,
                 maxX: position.x + BossArena.bossBodyWidth - 1, maxY: position.y + BossArena.bossBodyHeight - 1)
    }

    /// The areas the current attack covers from the start of its windup to the
    /// end of its strike, clipped to the box inside the arena's wall ring; empty
    /// while recovering. For a summon, the places the adds appear.
    public var dangerRects: [CellRect] {
        guard status == .engaged, let target else { return [] }
        let kind: AttackKind
        switch stage {
        case .recover: return []
        case .windup(let current), .strike(let current): kind = current
        }
        let interior = interiorRect
        let rects: [CellRect]
        switch kind {
        case .shardBurst:
            rects = [Self.rect(minX: target.x + FixtureCharacter.width / 2 - Self.burstSide / 2,
                               minY: target.y + FixtureCharacter.height / 2 - Self.burstSide / 2,
                               width: Self.burstSide, height: Self.burstSide)]
        case .prismBeam:
            rects = [Self.rect(minX: interior.minX, minY: target.y,
                               width: interior.maxX - interior.minX + 1, height: Self.beamHeight)]
        case .floorEruption:
            let width = Self.eruptionColumnWidth
            let spacing = Self.eruptionColumnSpacing
            let targetColumn = target.x + FixtureCharacter.width / 2 - width / 2
            let columnsBefore = (targetColumn + width - 1 - interior.minX) / spacing
            rects = stride(from: targetColumn - columnsBefore * spacing, through: interior.maxX, by: spacing).map {
                Self.rect(minX: $0, minY: interior.minY, width: width, height: Self.eruptionHeight)
            }
        case .summon:
            rects = arena.addSpots.map {
                Self.rect(minX: $0.x, minY: $0.y, width: BossArena.addBodySide, height: BossArena.addBodySide)
            }
        }
        return rects.compactMap { Self.intersection($0, interior) }
    }

    /// Runs one tick: engages once the player is inside, then takes hits, then
    /// moves and attacks. Does nothing while the player is outside a dormant
    /// arena or after the defeat.
    mutating func advance(_ input: TickInput) -> TickResult {
        var result = TickResult()
        switch status {
        case .dormant:
            guard arena.containsBody(origin: input.bodyOrigin) else { return result }
            status = .engaged
            result.didEngage = true
        case .engaged:
            break
        case .defeated:
            return result
        }

        result.dismissedAddIds = Set(addIds).subtracting(input.livingCreatureIds)
        addIds.removeAll(where: result.dismissedAddIds.contains)

        let previousPhase = phase
        hitFlashTicksRemaining = max(0, hitFlashTicksRemaining - 1)
        takeHits(input)
        if health == 0 {
            defeat()
            result.didDefeat = true
            result.dismissedAddIds.formUnion(addIds)
            addIds = []
        } else if phase != previousPhase {
            patternIndex = 0
            startRecovering(ticks: Self.phaseChangeRecoverTicks)
        } else if !result.didEngage {
            advanceStage(bodyOrigin: input.bodyOrigin, result: &result)
        }
        return result
    }

    private mutating func takeHits(_ input: TickInput) {
        let body = bodyRect
        var damage = 0
        for shot in input.shots {
            if case .creature = shot.owner { continue }
            guard !hitProjectileIds.contains(shot.projectileId), shot.cells.contains(where: body.contains) else { continue }
            hitProjectileIds.append(shot.projectileId)
            let multiplier = input.glassCannon && shot.owner == .player ? 2 : 1
            damage += max(0, Self.shotDamage + shot.damageBonus) * multiplier
        }
        // After the hits: the last path of a shot that just ended is still listed.
        hitProjectileIds.removeAll { !input.liveProjectileIds.contains($0) }

        for blast in input.blasts {
            // From the nearest body cell: the center is out of reach of a blast
            // at the body's own edge.
            let nearestX = min(max(blast.center.x, body.minX), body.maxX)
            let nearestY = min(max(blast.center.y, body.minY), body.maxY)
            guard explosionReachesCreature(dx: nearestX - blast.center.x, dy: nearestY - blast.center.y,
                                           radius: blast.radius) else { continue }
            damage += max(0, blast.power)
        }

        guard damage > 0 else { return }
        health = max(0, health - damage)
        hitFlashTicksRemaining = Creature.hitFlashDurationTicks
    }

    private mutating func defeat() {
        status = .defeated
        startRecovering(ticks: 0)
        patternIndex = 0
        hitFlashTicksRemaining = 0
        hitProjectileIds = []
    }

    private mutating func startRecovering(ticks: Int) {
        stage = .recover
        stageTicksRemaining = ticks
        target = nil
    }

    private mutating func advanceStage(bodyOrigin: CellPosition, result: inout TickResult) {
        stageTicksRemaining -= 1
        guard stageTicksRemaining <= 0 else {
            if stage == .recover, stageTicksRemaining.isMultiple(of: Self.ticksPerMove) {
                drift(toward: bodyOrigin)
            }
            return
        }
        switch stage {
        case .recover:
            let kind = Self.pattern(phase: phase)[patternIndex]
            stage = .windup(kind)
            stageTicksRemaining = kind.windupTicks
            target = bodyOrigin
        case .windup(let kind):
            stage = .strike(kind)
            stageTicksRemaining = kind.strikeTicks
            land(kind, bodyOrigin: bodyOrigin, result: &result)
            if kind.strikeTicks == 0 { finishAttack() }
        case .strike:
            finishAttack()
        }
    }

    private func land(_ kind: AttackKind, bodyOrigin: CellPosition, result: inout TickResult) {
        switch kind {
        case .shardBurst, .prismBeam, .floorEruption:
            let body = Self.rect(minX: bodyOrigin.x, minY: bodyOrigin.y,
                                 width: FixtureCharacter.width, height: FixtureCharacter.height)
            if dangerRects.contains(where: { Self.intersection($0, body) != nil }) {
                result.playerDamage = kind.damage
            }
        case .summon:
            let count = min(Self.addsPerSummon, Self.maxAdds - addIds.count)
            if count > 0 {
                result.summon = SummonRequest(count: count, spots: arena.addSpots)
            }
        }
    }

    private mutating func finishAttack() {
        patternIndex = (patternIndex + 1) % Self.pattern(phase: phase).count
        startRecovering(ticks: Self.recoverTicks(phase: phase))
    }

    /// One cell toward the column that centers the boss over the player.
    private mutating func drift(toward bodyOrigin: CellPosition) {
        let interior = interiorRect
        let centered = bodyOrigin.x + FixtureCharacter.width / 2 - BossArena.bossBodyWidth / 2
        let goal = min(max(centered, interior.minX), interior.maxX - BossArena.bossBodyWidth + 1)
        position = CellPosition(x: position.x + (goal - position.x).signum(), y: position.y)
    }

    /// The box inside the wall ring; its bottom rows hold the raised floors.
    private var interiorRect: CellRect {
        let outer = arena.outerRect
        let wall = BossArena.wallThickness
        return CellRect(minX: outer.minX + wall, minY: outer.minY + wall,
                        maxX: outer.maxX - wall, maxY: outer.maxY - wall)
    }

    private static func rect(minX: Int, minY: Int, width: Int, height: Int) -> CellRect {
        CellRect(minX: minX, minY: minY, maxX: minX + width - 1, maxY: minY + height - 1)
    }

    /// The cells two rects share; nil when they are apart.
    private static func intersection(_ first: CellRect, _ second: CellRect) -> CellRect? {
        guard first.penetrationX(with: second) > 0, first.penetrationY(with: second) > 0 else { return nil }
        return CellRect(minX: max(first.minX, second.minX), minY: max(first.minY, second.minY),
                        maxX: min(first.maxX, second.maxX), maxY: min(first.maxY, second.maxY))
    }
}

import Foundation

/// A deterministic, ground-bound hostile entity in a CaveRun session.
public struct Creature: Sendable {
    /// The kind of creature; maps to a `CreatureSpecies` catalog entry.
    public enum Kind: String, Equatable, Sendable, CaseIterable {
        case crawler, basher, scuttler, bounder, skitter
        case emberwing, slimeskimmer, crystalstalker
        case spitling, chargeshade, burstback, turretmoth, healmender, cowardmite, suicidegrub
        case smallWorm, largeWorm
        case broodmaw, broodmite, splitwing, splitling
        case hexmage
        case summoner, minion
    }

    /// A single segment of a segmented worm body.
    public struct WormSegment: Equatable, Sendable {
        public let position: CellPosition

        public init(position: CellPosition) {
            self.position = position
        }
    }

    /// Ordered head-to-tail segments of a burrowing worm.
    /// Invariant: no two segments occupy the same CellPosition.
    public struct SegmentedBody: Equatable, Sendable {
        public private(set) var segments: [WormSegment]

        /// Builds the initial body with `segmentCount` segments trailing behind the head
        /// in the negative `direction` (right → left for direction=1).
        public init(headPosition: CellPosition, segmentCount: Int, direction: Int) {
            let dir = direction == 0 ? 1 : (direction > 0 ? 1 : -1)
            var segs: [WormSegment] = []
            segs.reserveCapacity(segmentCount)
            var seen: Set<CellPosition> = []

            guard Simulation.coordinateBounds.contains(headPosition.x),
                  Simulation.coordinateBounds.contains(headPosition.y) else {
                self.segments = []
                return
            }

            for i in 0..<segmentCount {
                let pos = CellPosition(x: headPosition.x - i * dir, y: headPosition.y)
                guard Simulation.coordinateBounds.contains(pos.x),
                      Simulation.coordinateBounds.contains(pos.y) else { break }
                if seen.insert(pos).inserted {
                    segs.append(WormSegment(position: pos))
                }
            }
            self.segments = segs
        }

        /// Internal initializer used to restore a saved segmented body.
        internal init(segments: [WormSegment]) {
            self.segments = segments
        }

        public var allCells: [CellPosition] { segments.map(\.position) }
        public var headPosition: CellPosition { segments.first?.position ?? CellPosition(x: 0, y: 0) }
        public var head: WormSegment? { segments.first }
        public var tail: WormSegment? { segments.last }
        public var isEmpty: Bool { segments.isEmpty }

        /// Deterministic follow-the-trail update.
        /// Each segment i moves to segment i-1's PREVIOUS position.
        /// If the target cell is already occupied by a prior segment this update, segment i stays put.
        /// After all moves, a defensive pass truncates any remaining duplicates (keeps first, drops later).
        /// Returns the cell newly occupied by the head (for excavation correlation), or nil if head didn't move or body is empty.
        public mutating func followTrail(newHeadPosition: CellPosition) -> CellPosition? {
            guard !segments.isEmpty else { return nil }
            let oldPositions = segments.map(\.position)
            var newSegments = [WormSegment]()
            newSegments.reserveCapacity(segments.count)
            newSegments.append(WormSegment(position: newHeadPosition))
            for i in 1..<segments.count {
                let target = oldPositions[i - 1]
                // Uniqueness: if target already taken by a prior segment this update, stay.
                if newSegments.contains(where: { $0.position == target }) {
                    newSegments.append(segments[i]) // stays put
                } else {
                    newSegments.append(WormSegment(position: target))
                }
            }
            // Final uniqueness check (defensive): if any duplicate, keep first, drop later (truncates tail if needed).
            var seen: Set<CellPosition> = []
            var finalSegments: [WormSegment] = []
            for seg in newSegments {
                if seen.insert(seg.position).inserted {
                    finalSegments.append(seg)
                }
            }
            let excavatedByHead = (oldPositions[0] != newHeadPosition) ? newHeadPosition : nil
            self.segments = finalSegments
            return excavatedByHead
        }
    }

    /// AI state.
    public enum State: String, Equatable, Sendable, CaseIterable {
        case idle, wander, chase, attack, windingUp, fleeing, dead
    }

    /// Source of damage applied to this creature.
    public enum DamageSource: String, Equatable, Sendable, CaseIterable {
        case material, projectile, explosion, contact
    }

    public let id: UInt64
    public let kind: Kind
    public var position: CellPosition
    public var state: State = .idle
    public var direction: Int = 1   // -1 left, +1 right
    public var health: Int
    public var phase: Int = 0       // movement and summon cadence counter
    public var stateTicks: Int = 0  // ticks in current state
    public var damageCooldown: Int = 0
    /// Armor points remaining; absorbs physical damage until depleted.
    /// Initialized from `species.baseArmor`.
    public var armor: Int = 0
    /// Active status effects, one slot per `CreatureStatus`. No heap allocation.
    public var statuses: StatusSlots = StatusSlots()
    public var lastDamageSource: DamageSource? = nil
    /// Ticks remaining for hit-flash visual (set when damaged, decremented each tick).
    public var hitFlashTicksRemaining: Int = 0
    /// True for exactly one tick when creature dies (used to spawn blood emitter).
    public var diedThisTick: Bool = false
    /// Cadence counter reused by per-mode steppers (e.g. hopper hop cycle).
    public var movementPhase: Int = 0
    // Attack state (session-only, not in snapshot)
    public var attackCooldownRemaining: Int = 0
    /// Ticks until this creature can bite the player again (0 = ready).
    public var bitePauseRemaining: Int = 0
    public var windUpRemaining: Int = 0
    /// Full length in ticks of this creature's wind-up.
    var windUpLength: Int { species(for: kind).windUpTicks }
    /// How far its wind-up has come: Q8, 256 on the last tick before the strike.
    /// 0 outside `.windingUp`.
    public var windUpProgress: Int {
        guard state == .windingUp else { return 0 }
        let length = windUpLength
        guard length > 0 else { return 256 }
        return 256 * min(max(length - windUpRemaining + 1, 0), length) / length
    }
    public var windUpTarget: CellPosition? = nil
    public var chargeDirection: Int? = nil
    /// Per-mode stepper resolved from the species catalog at creation.
    public var movementStepper: any CreatureMovementStepper

    /// Optional segmented worm body (head at index 0). Nil for non-burrower species.
    public var segmentedBody: SegmentedBody? = nil

    /// Velocity in cells per tick (x = horizontal, y = vertical).
    /// Updated each tick: non-zero only on movement ticks.
    public var velocity: SIMD2<Int32> = .zero

    /// Flask this creature carries and drops on death; cleared once dropped.
    public var carriedFlask: FlaskFill?

    /// The wand this creature casts from; nil unless its species has a
    /// `wandConfig`. Digested, not saved.
    public internal(set) var wandController: WandController?

    /// Waypoints being followed. Session-only: not saved, compared or digested.
    public internal(set) var currentPath: WaypointPath?
    /// Held path goal and request state. Session-only, like `currentPath`.
    public internal(set) var pathGoal: PathGoal?
    /// Waypoints passed (arrived or skipped). Session-only: not saved or
    /// compared; always 0 in Cave Run; folded into the digest only by
    /// `StreamedCreatures.appendCreatureDigest`.
    public internal(set) var patrolStep: Int = 0

    /// Id of the leader of this creature's pack; nil for a creature that
    /// spawned alone. Spawn data: not digested.
    public internal(set) var packId: UInt64?
    /// Set for the rest of the run once the player hurts a creature that is
    /// neutral to the player, which then treats the player as hostile.
    public internal(set) var provoked: Bool = false
    /// Id of the creature this one keeps fighting while it stays hostile,
    /// alive and within `loseInterestRadius`; never the player.
    public internal(set) var lockedTargetId: UInt64?

    /// Chebyshev radius, center to center, within which a hurt pack member
    /// alerts its mates.
    static let packAlertRadius = 32

    public init(id: UInt64, kind: Kind, position: CellPosition) {
        self.init(id: id, kind: kind, position: position, direction: 1)
    }

    /// Creates a creature; for `.burrower` species, builds an initial `segmentedBody`
    /// trailing behind `direction` at `position`.
    public init(id: UInt64, kind: Kind, position: CellPosition, direction: Int) {
        let sp = species(for: kind)
        self.id = id
        self.kind = kind
        self.position = position
        self.direction = direction
        self.health = sp.maxHealth
        self.armor = sp.baseArmor
        self.carriedFlask = sp.carriedFlask
        self.movementStepper = MovementStepperFactory.stepper(for: sp)
        if sp.movementMode == .burrower {
            self.segmentedBody = SegmentedBody(headPosition: position,
                                                segmentCount: sp.segmentCount,
                                                direction: direction)
        }
        if let config = sp.wandConfig {
            let slots: [Spell?] = config.slotBlueprintIds.map { blueprintId in
                guard let blueprint = RecipeRegistry.blueprintById[blueprintId] else {
                    preconditionFailure("Unknown wand blueprint \(blueprintId) for species \(sp.id)")
                }
                return Spell(blueprint: blueprint)
            }
            let wand = Wand(slots: slots, capacity: slots.count,
                            castDelayTicks: config.castDelayTicks,
                            rechargeTimeTicks: config.rechargeTimeTicks,
                            manaMax: config.manaMax, manaRegenPerTick: config.manaRegenPerTick,
                            spreadDegrees: config.spreadDegrees)
            // Seeded from the id alone: ids are deterministic and the loadout
            // never draws.
            self.wandController = WandController(
                wand: wand,
                manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                                   startingMana: wand.manaMax),
                seed: id ^ 0x4845_584D_4147_4500, wandIndex: 0)
        }
    }

    /// Whether the creature is alive.
    public var alive: Bool { state != .dead }

    /// Center cell of the creature (used for distance checks).
    public var center: CellPosition {
        CellPosition(x: position.x + width / 2, y: position.y + height / 2)
    }

    /// Width of the collision box (cells).
    public var width: Int { species(for: kind).width }
    /// Height of the collision box (cells).
    public var height: Int { species(for: kind).height }
    /// Maximum health for this kind.
    public var maxHealth: Int { species(for: kind).maxHealth }
    /// Ticks between movement steps.
    public var moveInterval: Int { species(for: kind).moveInterval }
    /// Chebyshev radius at which the creature detects the player.
    public var detectionRadius: Int { species(for: kind).detectionRadius }
    /// Chebyshev radius at which the creature loses interest.
    public var loseInterestRadius: Int { species(for: kind).loseInterestRadius }
    /// Ticks between material damage hits.
    public var materialDamageCooldown: Int { species(for: kind).materialDamageCooldown }
    /// Damage carried by the species' suicide-blast spawn. A blast damages a
    /// creature by the blast power, within `explosionReachesCreature`.
    public var explosionDamage: Int { species(for: kind).explosionDamage }
    /// Damage from a projectile hit.
    public var projectileDamage: Int { species(for: kind).projectileDamage }
    /// Number of `deathFluid` cells to emit on death.
    public var bloodCellCount: Int { species(for: kind).bloodCellCount }
    /// Gold amount of the guaranteed gold pickup dropped on death.
    public var goldDropCount: Int { species(for: kind).goldDropCount }

    // MARK: - Collision queries

    /// Returns `true` if `cell` lies inside this creature's body.
    public func contains(_ cell: CellPosition) -> Bool {
        guard alive else { return false }
        if let body = segmentedBody { return body.allCells.contains(cell) }
        return cell.x >= position.x && cell.x < position.x + width
            && cell.y >= position.y && cell.y < position.y + height
    }

    /// All cells occupied by the creature's body (head + segments for worms).
    public var bodyCells: [CellPosition] {
        guard alive else { return [] }
        if let body = segmentedBody { return body.allCells }
        var cells: [CellPosition] = []
        cells.reserveCapacity(width * height)
        for dy in 0..<height {
            for dx in 0..<width {
                cells.append(CellPosition(x: position.x + dx, y: position.y + dy))
            }
        }
        return cells
    }

    /// Marks the creature as dead.
    public mutating func remove() {
        state = .dead
    }

    /// Whether this creature reached its species' lifetime. Only expiry gets
    /// `phase` there, so a dead creature that did so died of age.
    var reachedLifetime: Bool {
        guard let lifetime = species(for: kind).lifetimeTicks else { return false }
        return phase >= lifetime
    }

}

/// Equatable ignoring the per-mode stepper (determined by kind).
extension Creature: Equatable {
    public static func == (lhs: Creature, rhs: Creature) -> Bool {
        lhs.id == rhs.id &&
        lhs.kind == rhs.kind &&
        lhs.position == rhs.position &&
        lhs.state == rhs.state &&
        lhs.direction == rhs.direction &&
        lhs.health == rhs.health &&
        lhs.phase == rhs.phase &&
        lhs.stateTicks == rhs.stateTicks &&
        lhs.damageCooldown == rhs.damageCooldown &&
        lhs.armor == rhs.armor &&
        lhs.statuses == rhs.statuses &&
        lhs.lastDamageSource == rhs.lastDamageSource &&
        lhs.hitFlashTicksRemaining == rhs.hitFlashTicksRemaining &&
        lhs.diedThisTick == rhs.diedThisTick &&
        lhs.movementPhase == rhs.movementPhase &&
        lhs.attackCooldownRemaining == rhs.attackCooldownRemaining &&
        lhs.windUpRemaining == rhs.windUpRemaining &&
        lhs.windUpTarget == rhs.windUpTarget &&
        lhs.chargeDirection == rhs.chargeDirection &&
        lhs.segmentedBody == rhs.segmentedBody &&
        lhs.carriedFlask == rhs.carriedFlask &&
        lhs.wandController == rhs.wandController &&
        lhs.packId == rhs.packId &&
        lhs.provoked == rhs.provoked &&
        lhs.lockedTargetId == rhs.lockedTargetId
    }
}

/// Crawler-specific AI, movement, and hazard handling for a ``Creature``.
///
/// The AI is a deterministic state machine (`idle → wander → chase → attack`)
/// driven by the completed tick and the player position. It never reads the
/// wall clock and never mutates the world directly; death blood is scheduled by
/// the owning ``CaveRun`` through the ordinary material command path.
extension Creature {
    public struct TickResult: Equatable, Sendable {
        /// Damage the creature took from hazardous materials this tick.
        public var materialDamage: Int = 0
        /// Whether the creature's body overlaps the character body this tick.
        public var contact: Bool = false
        /// Whether the creature's attack is blocked this tick (frozen).
        public var attackBlocked: Bool = false
        /// Whether the creature died this tick (health, hazard, or unsupported).
        public var died: Bool = false
        /// Projectiles to spawn this tick.
        public var projectileSpawns: [ProjectileSpawn] = []
        /// Explosions to spawn this tick.
        public var explosionSpawns: [ExplosionSpawn] = []
        /// Charge dash to execute this tick.
        public var chargeDash: ChargeDash? = nil
        /// Whether this healer should heal nearby allies this tick.
        public var healRequested: Bool = false
        /// Whether this summoner attempts to call a minion this tick.
        public var summonRequested: Bool = false
        /// Cells the worm head excavated this tick (only for burrowers). Nil for non-burrowers.
        public var excavations: [CellPosition]? = nil
    }

    /// Description of a projectile to spawn this tick.
    public struct ProjectileSpawn: Equatable, Sendable {
        public let blueprintId: String
        public let origin: CellPosition
        public let target: CellPosition
        public let owner: ProjectileOwner
        public init(blueprintId: String, origin: CellPosition, target: CellPosition, owner: ProjectileOwner) {
            self.blueprintId = blueprintId
            self.origin = origin
            self.target = target
            self.owner = owner
        }
    }

    /// Description of an explosion to spawn this tick.
    public struct ExplosionSpawn: Equatable, Sendable {
        public let center: CellPosition
        public let damage: Int
        public let radius: Int
        public let power: Int
        public init(center: CellPosition, damage: Int, radius: Int, power: Int) {
            self.center = center
            self.damage = damage
            self.radius = radius
            self.power = power
        }
    }

    /// Description of a charge dash to execute this tick.
    public struct ChargeDash: Equatable, Sendable {
        public let origin: CellPosition
        public let direction: Int
        public init(origin: CellPosition, direction: Int) {
            self.origin = origin
            self.direction = direction
        }
    }

    /// Ticks a hit flash lasts: the value `hitFlashTicksRemaining` is set to on
    /// a hit. Presentation scales the flash intensity by this duration.
    public static let hitFlashDurationTicks = 6

    /// Ticks the crawler idles before switching to wander.
    static let idleTicksBeforeWander = 120
    /// Ticks the crawler wanders without seeing the player before idling again.
    static let wanderTicksBeforeIdle = 300
    /// Ticks the crawler chases a player beyond `loseInterestRadius` before giving up.
    static let chaseTicksBeforeGivingUp = 60

    /// Advances the creature one gameplay tick.
    ///
    /// - Parameters:
    ///   - bounds: Valid x coordinates for the creature's body.
    ///   - materialAt: Material lookup for the completed tick.
    ///   - characterPosition: The character's lower-left cell.
    ///   - characterBody: The cells occupied by the character.
    ///   - territory: the territory this creature defends (streamed-run
    ///     member); nil for none.
    @discardableResult
    public mutating func advance(bounds: ClosedRange<Int>,
                                 materialAt: (CellPosition) -> Material,
                                 characterPosition: CellPosition,
                                 characterBody: Set<CellPosition>,
                                 territory: TerritoryComponent? = nil) -> TickResult {
        advance(bounds: bounds, materialAt: materialAt, characterPosition: characterPosition,
                characterBody: characterBody, territory: territory, targetMode: .player)
    }

    /// Advances the creature one gameplay tick against `targetMode`: the
    /// player, or a creature passed as `characterPosition` and
    /// `characterBody` (`CreatureTargetMode`).
    @discardableResult
    mutating func advance(bounds: ClosedRange<Int>,
                          materialAt: (CellPosition) -> Material,
                          characterPosition: CellPosition,
                          characterBody: Set<CellPosition>,
                          territory: TerritoryComponent?,
                          targetMode: CreatureTargetMode) -> TickResult {
        var result = TickResult()
        guard alive else { return result }

        // Clear diedThisTick at start of tick (it was true for exactly one tick after death)
        diedThisTick = false

        if damageCooldown > 0 { damageCooldown -= 1 }
        if hitFlashTicksRemaining > 0 { hitFlashTicksRemaining -= 1 }
        if attackCooldownRemaining > 0 { attackCooldownRemaining -= 1 }

        let spec = species(for: kind)
        // 0. Old age, before anything can hurt it: an expired creature neither
        // moves nor attacks on its last tick.
        if let lifetime = spec.lifetimeTicks, phase >= lifetime - 1 {
            phase = lifetime
            remove()
            result.died = true
            return result
        }

        // 1. Per-mode death rule (ground walker: unsupported; hopper: trapped in solid).
        guard !movementStepper.deathRule(at: position, bounds: bounds, materialAt: materialAt) else {
            remove()
            result.died = true
            return result
        }

        let cells = bodyCells

        // 2. Body scan for hazard/water/ice materials.
        var materialDamage: MaterialDamage = .none
        var inWater = false
        var inIce = false
        for cell in cells {
            switch materialAt(cell) {
            case .fire: materialDamage = MaterialDamage.heavier(materialDamage, MaterialDamage.DamageKind.fire)
            case .lava: materialDamage = MaterialDamage.heavier(materialDamage, MaterialDamage.DamageKind.lava)
            case .acid: materialDamage = MaterialDamage.heavier(materialDamage, MaterialDamage.DamageKind.acid)
            case .water: inWater = true
            case .ice: inIce = true
            default: break
            }
        }

        // 3. Status tick: decrement + expire + interactions from body scan.
        let statusResult = tickStatuses(materialScan: MaterialScan(inWater: inWater, inIce: inIce))

        // 4. AI state update (unchanged logic; skipped transitions if attackBlocked).
        if !statusResult.attackBlocked {
            updateState(cells: cells, characterPosition: characterPosition, characterBody: characterBody,
                        territory: territory, targetMode: targetMode)
        }

        // 5. Attack state machine (wind-up, cooldown, telegraph, projectile/explosion/heal).
        // A caster runs every tick so its wand's mana and cooldowns keep running.
        if spec.attackMode == .caster {
            updateCaster(spec: spec, canAct: !statusResult.attackBlocked && targetMode != .none,
                         characterPosition: characterPosition, materialAt: materialAt, result: &result)
        } else if !statusResult.attackBlocked, targetMode != .none {
            updateAttackState(cells: cells, characterPosition: characterPosition, characterBody: characterBody,
                              materialAt: materialAt, bounds: bounds, result: &result)
        }

        // 6. Movement on cadence — skipped if movementBlocked (frozen/stunned).
        // A caster in body contact (.attack) still moves, to back away.
        phase += 1
        if let summon = spec.summonProfile, phase % summon.intervalTicks == 0, !statusResult.attackBlocked {
            result.summonRequested = true
        }
        let casterEngaged = spec.attackMode == .caster && (state == .chase || state == .attack)
        if !statusResult.movementBlocked && (casterEngaged || state == .wander || state == .chase || state == .fleeing),
           phase % moveInterval == 0 {
            // Flee away from player; stepper handles support/death rules.
            if state == .fleeing {
                direction = position.x < characterPosition.x ? -1 : 1
            }
            // A patrolling member that stands within a column of its target
            // takes the next waypoint, then faces the target's column.
            var patrolling = false
            var patrolAdvanced = false
            if let territory, var target = patrolTarget(territory: territory, characterPosition: characterPosition) {
                patrolling = true
                if abs(center.x - target.x) <= 1 {
                    patrolStep += 1
                    patrolAdvanced = true
                    target = territory.waypoints[Self.patrolWaypointIndex(id: id, step: patrolStep,
                                                                         count: territory.waypoints.count)]
                }
                let dx = target.x - center.x
                if dx != 0 {
                    direction = dx > 0 ? 1 : -1
                }
            }
            // An engaged caster keeps its distance; a chasing path follower
            // moves along its path; otherwise the per-mode stepper moves it.
            let oldPosition = position
            if casterEngaged {
                position = casterMove(spec: spec, characterPosition: characterPosition,
                                      bounds: bounds, materialAt: materialAt) ?? position
            } else if state == .chase, let next = advanceAlongPath(bounds: bounds, materialAt: materialAt) {
                position = next
            } else {
                position = movementStepper.step(into: position, direction: &direction,
                                               movementPhase: &movementPhase,
                                               bounds: bounds, materialAt: materialAt,
                                               characterPosition: characterPosition, state: state)
            }
            // A patrolling member blocked by a wall or a ledge skips to the
            // next waypoint, so it never sticks on an unreachable one.
            if patrolling, !patrolAdvanced, position == oldPosition {
                patrolStep += 1
            }
            // Compute velocity (cells per tick) for animation state machine.
            velocity = SIMD2<Int32>(Int32(position.x - oldPosition.x), Int32(position.y - oldPosition.y))

            // Segmented worm (burrower): excavate if the head moved into diggable terrain,
            // then advance the segment trail.
            if let body = segmentedBody, position != oldPosition {
                let mat = materialAt(position)
                if Material.isDiggable(mat, digPower: spec.digPower) {
                    result.excavations = [position]
                }
                var newBody = body
                _ = newBody.followTrail(newHeadPosition: position)
                segmentedBody = newBody
            }
        }

        // Contact evaluation uses the current body (segments included).
        result.contact = targetMode != .none && bodyCells.contains { characterBody.contains($0) }
        result.attackBlocked = statusResult.attackBlocked
        if result.contact, state == .chase, !statusResult.attackBlocked {
            state = .attack
            stateTicks = 0
        } else if !result.contact, state == .attack {
            state = .chase
            stateTicks = 0
        }

        // 7. Hazard damage at new position via applyDamage (cooldown-gated).
        if materialDamage != .none, damageCooldown == 0 {
            let dmg = applyDamage(materialDamage.amount, type: materialDamage.type, source: .material,
                                  statusSource: materialDamage.statusSource)
            result.materialDamage = dmg.healthDamage
            damageCooldown = materialDamageCooldown
            if !alive {
                result.died = true
                return result
            }
        }

        // 8. Status periodic damage (burning/poisoned) via applyPeriodicDamage (skips status side effects).
        for (dmgType, amount) in statusResult.periodicDamageByType {
            applyPeriodicDamage(amount, type: dmgType, source: .material)
            // No cooldown for status damage
            if !alive {
                result.died = true
                return result
            }
        }

        return result
    }

    // MARK: - Path following

    /// Whether this kind follows waypoint paths: ground walkers that move,
    /// except casters, which keep their distance (`casterMove`).
    static func followsPaths(_ kind: Kind) -> Bool {
        let spec = species(for: kind)
        return spec.movementMode == .ground && spec.attackMode != .stationaryTurret
            && spec.attackMode != .caster
    }

    // MARK: - Patrol

    /// Chebyshev distance from the character's center beyond which a
    /// wandering territory member patrols: two chunks.
    static let patrolMinPlayerDistance = 2 * SimulationGrid.chunkSize

    /// The waypoint a member with `id` heads for after passing `step`
    /// waypoints of `count`: array order, starting at `id % count`.
    static func patrolWaypointIndex(id: UInt64, step: Int, count: Int) -> Int {
        (Int(id % UInt64(count)) + step % count) % count
    }

    /// The waypoint this creature walks toward, or nil when it does not
    /// patrol: only a live, wandering member of `territory` with waypoints,
    /// of a kind that follows paths, farther than `patrolMinPlayerDistance`
    /// from the character's center patrols.
    func patrolTarget(territory: TerritoryComponent?, characterPosition: CellPosition) -> CellPosition? {
        guard alive, state == .wander, let territory, !territory.waypoints.isEmpty, Self.followsPaths(kind),
              chebyshev(center, characterCenter(characterPosition)) > Self.patrolMinPlayerDistance else {
            return nil
        }
        return territory.waypoints[Self.patrolWaypointIndex(id: id, step: patrolStep,
                                                            count: territory.waypoints.count)]
    }

    /// The search this creature wants this tick, or nil when it follows no
    /// path now. The goal is held: `target` replaces it only after a finished
    /// search, every `replanEveryTicks` or once it is `earlyReplanCells` away.
    mutating func requestPath(to target: CellPosition, worldTick: UInt64) -> PathRequest? {
        guard alive, state == .chase, Self.followsPaths(kind) else {
            currentPath = nil
            pathGoal = nil
            return nil
        }
        var hold = pathGoal ?? PathGoal(goal: target, lastPathRequestTick: worldTick,
                                        searching: false, stalled: false, pausedUntilTick: 0)
        if hold.stalled {
            hold.pausedUntilTick = worldTick + UInt64(WaypointPath.abandonPauseTicks)
            hold.stalled = false
        }
        guard worldTick >= hold.pausedUntilTick else {
            // Not asking drops any running search: the next request takes a new goal.
            hold.searching = false
            pathGoal = hold
            return nil
        }
        // A goal that changes under a running search restarts it, so a long
        // search would never finish.
        if !hold.searching,
           worldTick >= hold.lastPathRequestTick + UInt64(WaypointPath.replanEveryTicks)
            || chebyshev(target, hold.goal) > WaypointPath.earlyReplanCells {
            hold.goal = target
            hold.lastPathRequestTick = worldTick
        }
        pathGoal = hold
        return PathRequest(requesterId: id, start: position, goal: hold.goal,
                           costLimit: WaypointPath.searchCostLimit, movementMode: .ground)
    }

    /// Applies the pathfinder's answer to the latest `requestPath`. Only a
    /// complete path is followed.
    mutating func receivePath(_ result: PathResult) {
        precondition(result.requesterId == id, "path result delivered to another creature")
        guard let hold = pathGoal else { return }
        pathGoal?.searching = result.status == .searching
        switch result.status {
        case .searching:
            break
        case .unreachable:
            currentPath = nil
        case .found:
            // The search has no gravity: a path that climbs or drops further
            // than the follower can reach is no path for a walker.
            guard let waypoints = result.path, waypoints.allSatisfy({
                abs($0.y - waypoints[0].y) <= WaypointPath.verticalReachCells
            }) else {
                currentPath = nil
                return
            }
            if currentPath?.waypoints != waypoints || currentPath?.goal != hold.goal {
                currentPath = WaypointPath(waypoints: waypoints, goal: hold.goal,
                                           lastPathRequestTick: hold.lastPathRequestTick)
            }
        }
    }

    /// The next position along `currentPath`: one cell along the floor, or a
    /// hop onto a floor one cell higher or lower. Returns nil, dropping the
    /// path, when it is used up or no move towards its target is legal.
    mutating func advanceAlongPath(bounds: ClosedRange<Int>,
                                   materialAt: (CellPosition) -> Material) -> CellPosition? {
        guard var path = currentPath else { return nil }
        let reference = CellPosition(x: position.x + width / 2, y: position.y)
        let last = path.waypoints.count - 1
        while path.currentIndex < last, hasPassed(path.currentIndex, of: path, at: reference) {
            path.currentIndex += 1
        }
        if path.currentIndex == last, reference.y == path.goal.y,
           navigationColumn(reference.x) == navigationColumn(path.goal.x) {
            currentPath = nil
            return nil
        }
        let aim = path.currentIndex < last ? path.waypoints[path.currentIndex] : path.goal
        let step = (aim.x - reference.x).signum()
        guard step != 0,
              let next = pathMove(step: step, climbing: aim.y >= reference.y,
                                  bounds: bounds, materialAt: materialAt) else {
            currentPath = nil
            pathGoal?.stalled = true
            return nil
        }
        direction = step
        currentPath = path
        return next
    }

    /// Whether the follower at `reference` is in the tile column of the
    /// intermediate waypoint `index`, or beyond it towards the next one.
    private func hasPassed(_ index: Int, of path: WaypointPath, at reference: CellPosition) -> Bool {
        let waypoint = path.waypoints[index]
        guard abs(reference.y - waypoint.y) <= WaypointPath.verticalReachCells else { return false }
        let onward = (path.waypoints[index + 1].x - waypoint.x).signum()
        return navigationColumn(reference.x) == navigationColumn(waypoint.x)
            || (reference.x - waypoint.x) * onward > 0
    }

    /// Column of the navigation tile holding cell column `x` (floor division).
    private func navigationColumn(_ x: Int) -> Int {
        x >> NavigationGrid.tileEdge.trailingZeroBitCount
    }

    /// The longest single move of a kind, in cells per axis: the hop of
    /// `pathMove` over the body width onto a floor one row away. No stepper
    /// moves further, so `velocity` never exceeds it either.
    public static func longestMove(of kind: Kind) -> (columns: Int, rows: Int) {
        (species(for: kind).width, 1)
    }

    /// A walk, else a hop to the nearest column within the body width that
    /// stands one row higher or lower. A hop crosses only clear cells.
    private func pathMove(step: Int, climbing: Bool, bounds: ClosedRange<Int>,
                          materialAt: (CellPosition) -> Material) -> CellPosition? {
        let walk = CellPosition(x: position.x + step, y: position.y)
        if isSafeFooting(at: walk, bounds: bounds, materialAt: materialAt) { return walk }
        for rise in climbing ? [1, -1] : [-1, 1] {
            for distance in 1...width {
                let x = position.x + step * distance
                let crossed = CellPosition(x: x, y: max(position.y, position.y + rise))
                guard isClear(at: crossed, materialAt: materialAt) else { break }
                let landing = CellPosition(x: x, y: position.y + rise)
                if isSafeFooting(at: landing, bounds: bounds, materialAt: materialAt) { return landing }
            }
        }
        return nil
    }

    /// Whether the creature can stand at `corner` without touching a damaging
    /// cell with its body or its floor row.
    func isSafeFooting(at corner: CellPosition, bounds: ClosedRange<Int>,
                       materialAt: (CellPosition) -> Material) -> Bool {
        guard movementStepper.canStand(at: corner, bounds: bounds, materialAt: materialAt) else {
            return false
        }
        for dy in -1..<height {
            for dx in 0..<width
            where PathTerrainClass(materialAt(CellPosition(x: corner.x + dx, y: corner.y + dy))) == .damaging {
                return false
            }
        }
        return true
    }

    /// Whether the body at `corner` overlaps no blocking or damaging cell.
    private func isClear(at corner: CellPosition, materialAt: (CellPosition) -> Material) -> Bool {
        for dy in 0..<height {
            for dx in 0..<width {
                let material = materialAt(CellPosition(x: corner.x + dx, y: corner.y + dy))
                if material.blocksCharacter || PathTerrainClass(material) == .damaging { return false }
            }
        }
        return true
    }

    // MARK: - Caster

    /// One tick of a caster: its telegraph, its wand and the shots the wand
    /// releases, all aimed at the player's center. The wand ticks exactly once
    /// here, whether or not the caster can cast.
    private mutating func updateCaster(spec: CreatureSpecies, canAct: Bool,
                                       characterPosition: CellPosition,
                                       materialAt: (CellPosition) -> Material,
                                       result: inout TickResult) {
        let origin = center
        let aim = characterCenter(characterPosition)
        let eligible = canAct && chebyshev(origin, aim) <= spec.detectionRadius
            && hasLineOfSight(to: aim, materialAt: materialAt)

        if !eligible {
            // An interrupted volley ends; the next one telegraphs afresh.
            wandController?.cancelCast()
            if windUpRemaining > 0 || state == .windingUp {
                windUpRemaining = 0
                windUpTarget = nil
                state = .chase
                stateTicks = 0
            }
        } else if windUpRemaining > 0 {
            windUpRemaining -= 1
            state = .windingUp
            stateTicks += 1
            if windUpRemaining == 0 {
                _ = wandController?.tryStartCast()
                windUpTarget = nil
                state = .chase
                stateTicks = 0
            }
        }

        let casts = wandController?.tick() ?? []
        _ = wandController?.drainCastEvents()
        for cast in casts {
            result.projectileSpawns.append(ProjectileSpawn(blueprintId: cast.blueprint.id, origin: origin,
                                                           target: aim, owner: .creature(id: id, kind: kind)))
        }

        // Telegraph only a volley the wand can start: tried on a copy.
        guard eligible, windUpRemaining == 0, attackCooldownRemaining == 0,
              var trial = wandController, trial.castState == .idle,
              trial.tryStartCast() == .started else { return }
        startWindUp(spec: spec, target: aim)
    }

    /// An engaged caster's step: away from a player closer than
    /// `preferredMinimumDistance`, toward one further off that it cannot cast
    /// at, else nil (hold). Only onto safe footing.
    private mutating func casterMove(spec: CreatureSpecies, characterPosition: CellPosition,
                                     bounds: ClosedRange<Int>,
                                     materialAt: (CellPosition) -> Material) -> CellPosition? {
        let aim = characterCenter(characterPosition)
        let toward = center.x < aim.x ? 1 : -1
        direction = toward
        let distance = chebyshev(center, aim)
        if distance < spec.preferredMinimumDistance {
            return pathMove(step: -toward, climbing: false, bounds: bounds, materialAt: materialAt)
        }
        guard distance > spec.preferredMinimumDistance,
              distance > spec.detectionRadius || !hasLineOfSight(to: aim, materialAt: materialAt) else {
            return nil
        }
        return pathMove(step: toward, climbing: false, bounds: bounds, materialAt: materialAt)
    }

    // MARK: - Attack state machine

    private mutating func updateAttackState(cells: [CellPosition],
                                            characterPosition: CellPosition,
                                            characterBody: Set<CellPosition>,
                                            materialAt: (CellPosition) -> Material,
                                            bounds: ClosedRange<Int>,
                                            result: inout TickResult) {
        let spec = species(for: kind)
        let distance = chebyshev(center, characterCenter(characterPosition))

        // Count down wind-up.
        if windUpRemaining > 0 {
            windUpRemaining -= 1
            state = .windingUp
            stateTicks += 1
            if windUpRemaining == 0 {
                // Wind-up complete: execute attack.
                executeAttack(spec: spec, characterPosition: characterPosition,
                              characterBody: characterBody, materialAt: materialAt,
                              bounds: bounds, result: &result)
                if alive {
                    attackCooldownRemaining = spec.attackCooldown
                    // Stationary turrets stay idle; other modes chase after firing.
                    state = spec.attackMode == .stationaryTurret ? .idle : .chase
                    stateTicks = 0
                }
            }
            return
        }

        // Handle coward flee state.
        if state == .fleeing {
            stateTicks += 1
            // Flee movement is handled by the stepper (no attack).
            if health > Int(Double(spec.maxHealth) * spec.fleeHealthThreshold) {
                state = .chase
                stateTicks = 0
            }
            return
        }

        // Not winding up, not fleeing. Check if we can attack.
        let seesPlayer = distance <= spec.detectionRadius

        // Ally healer: wind up to heal nearby allies (doesn't require seeing player).
        if spec.attackMode == .allyHealer && attackCooldownRemaining == 0 {
            startWindUp(spec: spec, target: center)
        } else if seesPlayer && attackCooldownRemaining == 0 {
            // Determine if we should start wind-up based on attack mode.
            switch spec.attackMode {
            case .melee:
                // Melee is handled by contact in advance(); no wind-up needed.
                break

            case .aimedBolt, .burst, .stationaryTurret:
                // Requires LOS and in range. Wind up before firing.
                // Aim at character center (not lower-left corner).
                let characterCenter = CellPosition(x: characterPosition.x + FixtureCharacter.width / 2,
                                                   y: characterPosition.y + FixtureCharacter.height / 2)
                guard hasLineOfSight(to: characterCenter, materialAt: materialAt) else { return }
                guard distance <= spec.detectionRadius else { return }
                startWindUp(spec: spec, target: characterPosition)

            case .chargeDash:
                // Requires rough alignment (same Y ±1) and distance.
                guard abs(position.y - characterPosition.y) <= 1 else { return }
                guard distance >= 3 && distance <= 20 else { return }
                startWindUp(spec: spec, target: characterPosition)

            case .suicideBlast:
                // Trigger when player is close.
                guard distance <= 4 else { return }
                startWindUp(spec: spec, target: center)

            case .cowardFlee:
                // Flee when health below threshold.
                if health <= Int(Double(spec.maxHealth) * spec.fleeHealthThreshold) {
                    state = .fleeing
                    stateTicks = 0
                }

            case .allyHealer:
                // Handled above.
                break

            case .caster:
                // Runs in updateCaster.
                break
            }
        }
    }

    private mutating func startWindUp(spec: CreatureSpecies, target: CellPosition) {
        windUpRemaining = windUpLength
        windUpTarget = target
        state = .windingUp
        stateTicks = 0
        // For charge dash, determine direction at wind-up start.
        if spec.attackMode == .chargeDash {
            let dx = target.x - center.x
            chargeDirection = dx == 0 ? 0 : (dx > 0 ? 1 : -1)
        }
    }

    private mutating func executeAttack(spec: CreatureSpecies,
                                        characterPosition: CellPosition,
                                        characterBody: Set<CellPosition>,
                                        materialAt: (CellPosition) -> Material,
                                        bounds: ClosedRange<Int>,
                                        result: inout TickResult) {
        let origin = center

        switch spec.attackMode {
        case .aimedBolt:
            if let blueprintId = spec.projectileBlueprintId {
                result.projectileSpawns.append(ProjectileSpawn(blueprintId: blueprintId, origin: origin, target: characterPosition, owner: .creature(id: id, kind: kind)))
            }

        case .burst:
            if let blueprintId = spec.projectileBlueprintId {
                // Three projectiles: center, left, right spread.
                // Deterministic integer math (no floating-point trig).
                let dx = characterPosition.x - origin.x
                let dy = characterPosition.y - origin.y
                let len = max(abs(dx), abs(dy), 1)
                let dirX = dx / len
                let dirY = dy / len
                // Perpendicular vector for spread (rotate 90°).
                let perpX = -dirY
                let perpY = dirX
                let range = 10
                let spread = 3
                result.projectileSpawns.append(ProjectileSpawn(
                    blueprintId: blueprintId, origin: origin,
                    target: CellPosition(x: origin.x + dirX * range, y: origin.y + dirY * range), owner: .creature(id: id, kind: kind)))
                result.projectileSpawns.append(ProjectileSpawn(
                    blueprintId: blueprintId, origin: origin,
                    target: CellPosition(x: origin.x + dirX * range + perpX * spread,
                                         y: origin.y + dirY * range + perpY * spread), owner: .creature(id: id, kind: kind)))
                result.projectileSpawns.append(ProjectileSpawn(
                    blueprintId: blueprintId, origin: origin,
                    target: CellPosition(x: origin.x + dirX * range - perpX * spread,
                                         y: origin.y + dirY * range - perpY * spread), owner: .creature(id: id, kind: kind)))
            }

        case .chargeDash:
            if let dir = chargeDirection, dir != 0 {
                result.chargeDash = ChargeDash(origin: origin, direction: dir)
            }
            chargeDirection = nil

        case .suicideBlast:
            // Explosion at self position.
            result.explosionSpawns.append(ExplosionSpawn(center: origin,
                                                         damage: spec.explosionDamage * 2,
                                                         radius: spec.explosionRadius,
                                                         power: spec.explosionPower))
            // Suicide blast kills self.
            health = 0
            remove()
            diedThisTick = true
            result.died = true

        case .stationaryTurret:
            if let blueprintId = spec.projectileBlueprintId {
                // Turret doesn't move; aims at player.
                result.projectileSpawns.append(ProjectileSpawn(blueprintId: blueprintId, origin: origin, target: characterPosition, owner: .creature(id: id, kind: kind)))
            }

        case .allyHealer:
            healAllies(materialAt: materialAt, result: &result)

        case .cowardFlee, .melee, .caster:
            break
        }

        windUpTarget = nil
    }

    /// Heal all nearby allied creatures (within 8 cells Chebyshev).
    private mutating func healAllies(materialAt: (CellPosition) -> Material,
                                     result: inout TickResult) {
        // Actual ally lookup happens in CreatureTick.advance where all creatures are visible.
        // Here we just mark that heal was requested.
        result.healRequested = true
    }

    /// Bresenham line-of-sight check from creature center to target.
    /// Returns true if no `blocksCharacter` material is on the line.
    private func hasLineOfSight(to target: CellPosition, materialAt: (CellPosition) -> Material) -> Bool {
        let start = center
        let end = target
        let dx = abs(end.x - start.x)
        let dy = abs(end.y - start.y)
        let sx = start.x < end.x ? 1 : -1
        let sy = start.y < end.y ? 1 : -1
        var err = dx - dy
        var x = start.x
        var y = start.y

        while x != end.x || y != end.y {
            // Skip the start cell (creature's own body).
            if x != start.x || y != start.y {
                let mat = materialAt(CellPosition(x: x, y: y))
                if mat.blocksCharacter { return false }
            }
            let e2 = 2 * err
            if e2 > -dy {
                err -= dy
                x += sx
            }
            if e2 < dx {
                err += dx
                y += sy
            }
        }
        return true
    }

    /// Applies damage through the full pipeline: resistance → armor → health → status side effect.
    ///
    /// Order (deterministic):
    /// 1. multiplier = species.resistanceProfile.multiplier(for: type); if 0.0 → immune, return.
    /// 2. scaled = Int((Double(amount) * multiplier).rounded(.toNearestOrAwayFromZero))
    /// 3. If type == .physical and armor > 0: absorbed = min(scaled, armor); armor -= absorbed; scaled -= absorbed.
    /// 4. health = max(0, health - scaled); lastDamageSource = source.
    /// 5. Status side effect (only if scaled > 0 and not immune): fire → burning(120,1), frost → if wet present → frozen(180), electric → electrified(90), poison → poisoned(150,1), explosive → stunned(60). All via refresh rule.
    /// 6. If health == 0 → remove().
    mutating func applyDamage(_ amount: Int, type: DamageType, source: DamageSource, statusSource: StatusSource) -> DamageResult {
        let multiplier = species(for: kind).resistanceProfile.multiplier(for: type)
        if multiplier == 0.0 {
            return DamageResult(rawDamage: amount, scaledDamage: 0, armorAbsorbed: 0,
                               healthDamage: 0, immune: true)
        }

        let scaled = Int((Double(amount) * multiplier).rounded(.toNearestOrAwayFromZero))
        var armorAbsorbed = 0

        if type == .physical && armor > 0 {
            armorAbsorbed = min(scaled, armor)
            armor -= armorAbsorbed
        }

        let finalDamage = scaled - armorAbsorbed
        health = max(0, health - finalDamage)
        lastDamageSource = source

        var appliedStatus: CreatureStatus? = nil
        if finalDamage > 0 {
            switch type {
            case .fire:
                // Fire thaws frozen
                statuses.remove(.frozen)
                if self[.burning] == nil || self[.burning]!.remainingTicks < 120 || self[.burning]!.potency < 1 {
                    statuses.apply(StatusEffect(status: .burning, remainingTicks: 120, source: statusSource, potency: 1))
                    appliedStatus = .burning
                }
            case .frost:
                if self[.wet] != nil {
                    // Frost on wet → frozen
                    statuses.remove(.wet)
                    statuses.apply(StatusEffect(status: .frozen, remainingTicks: 180, source: statusSource, potency: 0))
                    appliedStatus = .frozen
                }
            case .electric:
                if self[.wet] != nil {
                    // Electric through wet → stunned
                    statuses.remove(.wet)
                    statuses.apply(StatusEffect(status: .stunned, remainingTicks: 60, source: statusSource, potency: 0))
                    appliedStatus = .stunned
                } else {
                    statuses.apply(StatusEffect(status: .electrified, remainingTicks: 90, source: statusSource, potency: 0))
                    appliedStatus = .electrified
                }
            case .poison:
                if self[.poisoned] == nil || self[.poisoned]!.remainingTicks < 150 || self[.poisoned]!.potency < 1 {
                    statuses.apply(StatusEffect(status: .poisoned, remainingTicks: 150, source: statusSource, potency: 1))
                    appliedStatus = .poisoned
                }
            case .explosive:
                if self[.stunned] == nil || self[.stunned]!.remainingTicks < 60 {
                    statuses.apply(StatusEffect(status: .stunned, remainingTicks: 60, source: statusSource, potency: 0))
                    appliedStatus = .stunned
                }
            default:
                break
            }
        }

        if health == 0 {
            remove()
        }

        return DamageResult(rawDamage: amount, scaledDamage: scaled, armorAbsorbed: armorAbsorbed,
                           healthDamage: finalDamage, immune: false, appliedStatus: appliedStatus)
    }

    /// Applies damage from an already-active status (burning/poisoned) WITHOUT
    /// re-applying status side effects. Routing periodic damage through
    /// `applyDamage` would let burning/poison refresh themselves every tick and
    /// never expire; this path keeps durations authoritative.
    @discardableResult
    mutating func applyPeriodicDamage(_ amount: Int, type: DamageType, source: DamageSource) -> DamageResult {
        let multiplier = species(for: kind).resistanceProfile.multiplier(for: type)
        if multiplier == 0.0 {
            return DamageResult(rawDamage: amount, scaledDamage: 0, armorAbsorbed: 0,
                               healthDamage: 0, immune: true)
        }

        let scaled = Int((Double(amount) * multiplier).rounded(.toNearestOrAwayFromZero))
        var armorAbsorbed = 0
        if type == .physical && armor > 0 {
            armorAbsorbed = min(scaled, armor)
            armor -= armorAbsorbed
        }

        let finalDamage = scaled - armorAbsorbed
        health = max(0, health - finalDamage)
        lastDamageSource = source

        if health == 0 {
            remove()
        }

        return DamageResult(rawDamage: amount, scaledDamage: scaled, armorAbsorbed: armorAbsorbed,
                           healthDamage: finalDamage, immune: false, appliedStatus: nil)
    }

    /// Decrements status durations, expires them, applies material-derived status changes
    /// and interaction rules, and produces periodic damage.
    ///
    /// Interaction order (deterministic):
    /// 1. Water clears burning: body overlaps water → remove burning, add/refresh wet(120).
    /// 2. Frost on wet → frozen: applying frost while wet present → remove wet, apply frozen(180).
    /// 3. Electric through wet → stunned: applying electric while wet present → remove wet, apply stunned(60).
    /// 4. Fire thaws frozen: applying fire while frozen present → remove frozen, apply burning(120).
    /// 5. Fire-immune species never receive burning (applyDamage already short-circuits).
    mutating func tickStatuses(materialScan: MaterialScan) -> StatusTickResult {
        var result = StatusTickResult()

        // Decrement durations and expire; burning and poisoned report their
        // damage for this tick, the final one included.
        let periodic = statuses.tickDurations()
        if let fire = periodic.fire {
            result.periodicDamageByType[.fire, default: 0] += fire
        }
        if let poison = periodic.poison {
            result.periodicDamageByType[.poison, default: 0] += poison
        }

        // Material-derived status changes (from body scan)
        if materialScan.inWater {
            // Water clears burning, adds/refreshes wet(120)
            statuses.applyWaterContact()
        }
        if materialScan.inIce {
            // Ice contact applies frost; frost-on-wet→frozen is handled in applyDamage
            // Only apply frozen if creature is already wet (matching the documented gate)
            if statuses[.wet] != nil {
                statuses.apply(StatusEffect(status: .frozen, remainingTicks: 180, source: .materialIce, potency: 0))
            }
        }

        // Determine movement/attack block (from post-tick status state)
        result.movementBlocked = statuses.movementBlocked
        result.attackBlocked = statuses.attackBlocked

        // Berserk doubles the bite (handled in CaveRun)

        return result
    }

    // MARK: - Status subscript convenience

    private subscript(_ status: CreatureStatus) -> StatusEffect? {
        get { statuses[status] }
        set { statuses[status] = newValue }
    }

    // MARK: - Hazard types

    private struct MaterialDamage: Equatable {
        enum DamageKind { case none, fire, lava, acid }
        var kind: DamageKind = .none
        var amount: Int = 0
        var type: DamageType = .physical
        var statusSource: StatusSource = .materialFire

        static var none: MaterialDamage { MaterialDamage(kind: .none) }

        static func heavier(_ current: MaterialDamage, _ candidate: DamageKind) -> MaterialDamage {
            let next = MaterialDamage.damage(for: candidate)
            // Heaviest-wins: keep whichever material deals more damage. Ties keep
            // the earlier cell (stable for deterministic scanning order).
            return next.amount > current.amount ? next : current
        }

        /// Creature material damage table, in creature health. The player's
        /// material damage is a separate rule, counted per touching cell
        /// (`CaveRun.hazardCellCounts`).
        private static func damage(for kind: DamageKind) -> MaterialDamage {
            switch kind {
            case .fire: return MaterialDamage(kind: .fire, amount: 1, type: .fire, statusSource: .materialFire)
            case .lava: return MaterialDamage(kind: .lava, amount: 2, type: .fire, statusSource: .materialLava)
            case .acid: return MaterialDamage(kind: .acid, amount: 1, type: .acid, statusSource: .materialAcid)
            case .none: return .none
            }
        }
    }

    struct MaterialScan: Equatable {
        let inWater: Bool
        let inIce: Bool
    }

    // MARK: - Internals

    private mutating func updateState(cells: [CellPosition],
                                      characterPosition: CellPosition,
                                      characterBody: Set<CellPosition>,
                                      territory: TerritoryComponent?,
                                      targetMode: CreatureTargetMode) {
        // Stationary turrets do not move or chase; they stay in place and attack.
        if species(for: kind).attackMode == .stationaryTurret {
            return
        }

        // With no target nothing is noticed and a chase or attack ends.
        if targetMode == .none {
            switch state {
            case .chase, .attack:
                state = .wander
                stateTicks = 0
                return
            default:
                break
            }
        }

        let playerCenter = characterCenter(characterPosition)
        let distance = chebyshev(center, playerCenter)
        let playerInTerritory = targetMode == .player && (territory?.cells.contains(playerCenter) ?? false)
        let noticesPlayer = targetMode != .none && (distance <= detectionRadius || playerInTerritory)
        let melee = targetMode != .none && cells.contains { characterBody.contains($0) }

        switch state {
        case .dead:
            return
        case .idle:
            if noticesPlayer {
                state = .chase
                stateTicks = 0
            } else {
                stateTicks += 1
                if stateTicks >= Self.idleTicksBeforeWander {
                    direction = -direction
                    state = .wander
                    stateTicks = 0
                }
            }
        case .wander:
            if noticesPlayer {
                state = .chase
                stateTicks = 0
            } else {
                stateTicks += 1
                if stateTicks >= Self.wanderTicksBeforeIdle {
                    state = .idle
                    stateTicks = 0
                }
            }
        case .chase:
            if melee {
                state = .attack
                stateTicks = 0
            } else if distance > loseInterestRadius && !playerInTerritory {
                stateTicks += 1
                if stateTicks >= Self.chaseTicksBeforeGivingUp {
                    state = .wander
                    stateTicks = 0
                }
            } else {
                stateTicks = 0
            }
        case .attack:
            if !melee {
                state = .chase
                stateTicks = 0
            }
        case .windingUp, .fleeing:
            // These states are managed by updateAttackState; do nothing here.
            break
        }
    }

    private func chebyshev(_ a: CellPosition, _ b: CellPosition) -> Int {
        max(abs(a.x - b.x), abs(a.y - b.y))
    }

    private func characterCenter(_ position: CellPosition) -> CellPosition {
        CellPosition(x: position.x + FixtureCharacter.width / 2,
                     y: position.y + FixtureCharacter.height / 2)
    }

}
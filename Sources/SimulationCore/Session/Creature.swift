import Foundation

/// A deterministic, ground-bound hostile entity in a CaveRun session.
public struct Creature: Sendable {
    /// The kind of creature; maps to a `CreatureSpecies` catalog entry.
    public enum Kind: String, Equatable, Sendable {
        case crawler, basher, scuttler, bounder, skitter
        case emberwing, slimeskimmer, crystalstalker
        case spitling, chargeshade, burstback, turretmoth, healmender, cowardmite, suicidegrub
    }

    /// AI state.
    public enum State: String, Equatable, Sendable {
        case idle, wander, chase, attack, windingUp, fleeing, dead
    }

    /// Source of damage applied to this creature.
    public enum DamageSource: String, Equatable, Sendable {
        case material, projectile, explosion, contact
    }

    public let id: UInt64
    public let kind: Kind
    public var position: CellPosition
    public var state: State = .idle
    public var direction: Int = 1   // -1 left, +1 right
    public var health: Int
    public var phase: Int = 0       // movement cadence counter
    public var stateTicks: Int = 0  // ticks in current state
    // Attack state (session-only, not in snapshot)
    public var attackCooldownRemaining: Int = 0
    public var windUpRemaining: Int = 0
    public var windUpTarget: CellPosition? = nil
    public var chargeDirection: Int? = nil
    public var damageCooldown: Int = 0
    public var burning: Bool = false
    public var lastDamageSource: DamageSource? = nil
    /// Ticks remaining for hit-flash visual (set when damaged, decremented each tick).
    public var hitFlashTicksRemaining: Int = 0
    /// True for exactly one tick when creature dies (used to spawn blood emitter).
    public var diedThisTick: Bool = false
    /// Cadence counter reused by per-mode steppers (e.g. hopper hop cycle).
    public var movementPhase: Int = 0
    /// Per-mode stepper resolved from the species catalog at creation.
    public var movementStepper: any CreatureMovementStepper

    public init(id: UInt64, kind: Kind, position: CellPosition) {
        self.id = id
        self.kind = kind
        self.position = position
        self.health = species(for: kind).maxHealth
        self.movementStepper = MovementStepperFactory.stepper(for: species(for: kind))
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
    /// Contact damage per tick when attacking.
    public var contactDamage: Int { species(for: kind).contactDamage }
    /// Ticks between material damage hits.
    public var materialDamageCooldown: Int { species(for: kind).materialDamageCooldown }
    /// Damage from explosion (radius ≤ 4 from center).
    public var explosionDamage: Int { species(for: kind).explosionDamage }
    /// Damage from a projectile hit.
    public var projectileDamage: Int { species(for: kind).projectileDamage }
    /// Number of blood cells to emit on death.
    public var bloodCellCount: Int { species(for: kind).bloodCellCount }
    /// Number of gold nugget cells to drop on death.
    public var goldDropCount: Int { species(for: kind).goldDropCount }

    // MARK: - Collision queries

    /// Returns `true` if `cell` lies inside this creature's body.
    public func contains(_ cell: CellPosition) -> Bool {
        guard alive else { return false }
        return cell.x >= position.x && cell.x < position.x + width
            && cell.y >= position.y && cell.y < position.y + height
    }

    /// All cells occupied by the creature's body.
    public var bodyCells: [CellPosition] {
        guard alive else { return [] }
        var cells: [CellPosition] = []
        cells.reserveCapacity(width * height)
        for dy in 0..<height {
            for dx in 0..<width {
                cells.append(CellPosition(x: position.x + dx, y: position.y + dy))
            }
        }
        return cells
    }

    /// Cells for the blood pool emitted on death (feet row).
    public func bloodCells() -> [CellPosition] {
        (0..<bloodCellCount).map { CellPosition(x: position.x + $0, y: position.y) }
    }

    /// Cells where gold nuggets are dropped on death.
    public func goldCells() -> [CellPosition] {
        // Drop gold one cell above the feet row to avoid overwriting blood.
        (0..<goldDropCount).map { CellPosition(x: position.x + $0, y: position.y + 1) }
    }

    /// Marks the creature as dead.
    public mutating func remove() {
        state = .dead
        burning = false
    }

    /// Material hazards that damage the creature (mirrors ChimeWarden.Hazard).
    internal enum Hazard: String, Equatable, Sendable {
        case fire, lava, acid

        var damage: Int {
            switch self {
            case .fire: return 1
            case .lava, .acid: return 2
            }
        }
        var ignites: Bool {
            switch self {
            case .fire, .lava: return true
            case .acid: return false
            }
        }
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
        lhs.attackCooldownRemaining == rhs.attackCooldownRemaining &&
        lhs.windUpRemaining == rhs.windUpRemaining &&
        lhs.windUpTarget == rhs.windUpTarget &&
        lhs.chargeDirection == rhs.chargeDirection &&
        lhs.damageCooldown == rhs.damageCooldown &&
        lhs.burning == rhs.burning &&
        lhs.lastDamageSource == rhs.lastDamageSource &&
        lhs.hitFlashTicksRemaining == rhs.hitFlashTicksRemaining &&
        lhs.diedThisTick == rhs.diedThisTick &&
        lhs.movementPhase == rhs.movementPhase
    }
}

/// Crawler-specific AI, movement, and hazard handling for a ``Creature``.
///
/// The AI is a deterministic state machine (`idle → wander → chase → attack`)
/// driven by the completed tick and the player position. It never reads the
/// wall clock and never mutates the world directly; death blood is scheduled by
/// the owning ``CaveRun`` through the ordinary material command path.
extension Creature {
    /// Description of a projectile to spawn this tick.
    public struct ProjectileSpawn: Equatable, Sendable {
        public let blueprintId: String
        public let origin: CellPosition
        public let target: CellPosition
        public init(blueprintId: String, origin: CellPosition, target: CellPosition) {
            self.blueprintId = blueprintId
            self.origin = origin
            self.target = target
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

    public struct TickResult: Equatable, Sendable {
        /// Damage the creature took from hazardous materials this tick.
        public var materialDamage: Int = 0
        /// Whether the creature's body overlaps the character body this tick.
        public var contact: Bool = false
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
    }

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
    @discardableResult
    public mutating func advance(bounds: ClosedRange<Int>,
                                 materialAt: (CellPosition) -> Material,
                                 characterPosition: CellPosition,
                                 characterBody: Set<CellPosition>) -> TickResult {
        var result = TickResult()
        guard alive else { return result }

        // Clear diedThisTick at start of tick (it was true for exactly one tick after death)
        diedThisTick = false

        if damageCooldown > 0 { damageCooldown -= 1 }
        if hitFlashTicksRemaining > 0 { hitFlashTicksRemaining -= 1 }
        if attackCooldownRemaining > 0 { attackCooldownRemaining -= 1 }

        // Per-mode death rule (ground walker: unsupported; hopper: trapped in solid).
        guard !movementStepper.deathRule(at: position, bounds: bounds, materialAt: materialAt) else {
            remove()
            result.died = true
            return result
        }

        let cells = bodyCells

        // Scan the body for hazards and water before moving.
        var hazard: Hazard?
        var inWater = false
        for cell in cells {
            switch materialAt(cell) {
            case .fire: hazard = heavier(hazard, .fire)
            case .lava: hazard = heavier(hazard, .lava)
            case .acid: hazard = heavier(hazard, .acid)
            case .water: inWater = true
            default: break
            }
        }
        if inWater { burning = false }

        // Decide the next state from the player's position.
        updateState(cells: cells, characterPosition: characterPosition, characterBody: characterBody)

        // Handle attack modes (wind-up, cooldown, telegraph, projectile/explosion/heal).
        updateAttackState(cells: cells, characterPosition: characterPosition, characterBody: characterBody,
                          materialAt: materialAt, bounds: bounds, result: &result)

        // Move on the cadence for active states.
        phase += 1
        if (state == .wander || state == .chase || state == .fleeing) && phase % moveInterval == 0 {
            // Flee away from player; stepper handles support/death rules.
            if state == .fleeing {
                direction = position.x < characterPosition.x ? -1 : 1
            }
            // Delegate to per-mode stepper for movement.
            position = movementStepper.step(into: position, direction: &direction,
                                           movementPhase: &movementPhase,
                                           bounds: bounds, materialAt: materialAt,
                                           characterPosition: characterPosition, state: state)
        }

        // Apply material damage at the (possibly new) position.
        if let hazard {
            if damageCooldown == 0 {
                damageCooldown = materialDamageCooldown
                health = max(0, health - hazard.damage)
                lastDamageSource = .material
                burning = hazard.ignites
                hitFlashTicksRemaining = 6
                result.materialDamage = hazard.damage
                if health == 0 {
                    remove()
                    diedThisTick = true
                    result.died = true
                    return result
                }
            } else if hazard.ignites {
                burning = true
            }
        }

        // Contact is evaluated after movement so a stepped-into player is hit.
        let contact = bodyCells.contains { characterBody.contains($0) }
        result.contact = contact
        if contact, state == .chase {
            state = .attack
            stateTicks = 0
        } else if !contact, state == .attack {
            state = .chase
            stateTicks = 0
        }

        return result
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
            }
        }
    }

    private mutating func startWindUp(spec: CreatureSpecies, target: CellPosition) {
        windUpRemaining = spec.windUpTicks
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
                result.projectileSpawns.append(ProjectileSpawn(blueprintId: blueprintId, origin: origin, target: characterPosition))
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
                    target: CellPosition(x: origin.x + dirX * range, y: origin.y + dirY * range)))
                result.projectileSpawns.append(ProjectileSpawn(
                    blueprintId: blueprintId, origin: origin,
                    target: CellPosition(x: origin.x + dirX * range + perpX * spread,
                                         y: origin.y + dirY * range + perpY * spread)))
                result.projectileSpawns.append(ProjectileSpawn(
                    blueprintId: blueprintId, origin: origin,
                    target: CellPosition(x: origin.x + dirX * range - perpX * spread,
                                         y: origin.y + dirY * range - perpY * spread)))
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
                result.projectileSpawns.append(ProjectileSpawn(blueprintId: blueprintId, origin: origin, target: characterPosition))
            }

        case .allyHealer:
            healAllies(materialAt: materialAt, result: &result)

        case .cowardFlee, .melee:
            break
        }

        windUpTarget = nil
    }

    /// Heal all nearby allied creatures (within 8 cells Chebyshev).
    private mutating func healAllies(materialAt: (CellPosition) -> Material,
                                     result: inout TickResult) {
        // Actual ally lookup happens in CaveRun.advanceCreatures where all creatures are visible.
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

    // MARK: - Internals

    private mutating func updateState(cells: [CellPosition],
                                      characterPosition: CellPosition,
                                      characterBody: Set<CellPosition>) {
        // Stationary turrets do not move or chase; they stay in place and attack.
        if species(for: kind).attackMode == .stationaryTurret {
            return
        }

        let distance = chebyshev(center, characterCenter(characterPosition))
        let seesPlayer = distance <= detectionRadius
        let melee = cells.contains { characterBody.contains($0) }

        switch state {
        case .dead:
            return
        case .idle:
            if seesPlayer {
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
            if seesPlayer {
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
            } else if distance > loseInterestRadius {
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

    private func heavier(_ current: Hazard?, _ candidate: Hazard) -> Hazard {
        guard let current else { return candidate }
        return candidate.damage > current.damage ? candidate : current
    }
}
import Foundation

/// A deterministic, ground-bound hostile entity in a CaveRun session.
public struct Creature: Sendable {
    /// The kind of creature; maps to a `CreatureSpecies` catalog entry.
    public enum Kind: String, Equatable, Sendable, CaseIterable {
        case crawler, basher, scuttler, bounder, skitter
        case emberwing, slimeskimmer, crystalstalker
    }

    /// AI state.
    public enum State: String, Equatable, Sendable, CaseIterable {
        case idle, wander, chase, attack, dead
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
    /// Per-mode stepper resolved from the species catalog at creation.
    public var movementStepper: any CreatureMovementStepper

    public init(id: UInt64, kind: Kind, position: CellPosition) {
        let sp = species(for: kind)
        self.id = id
        self.kind = kind
        self.position = position
        self.health = sp.maxHealth
        self.armor = sp.baseArmor
        self.movementStepper = MovementStepperFactory.stepper(for: sp)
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
    public struct TickResult: Equatable, Sendable {
        /// Damage the creature took from hazardous materials this tick.
        public var materialDamage: Int = 0
        /// Whether the creature's body overlaps the character body this tick.
        public var contact: Bool = false
        /// Whether the creature's attack is blocked this tick (frozen).
        public var attackBlocked: Bool = false
        /// Whether the creature died this tick (health, hazard, or unsupported).
        public var died: Bool = false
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
            updateState(cells: cells, characterPosition: characterPosition, characterBody: characterBody)
        }

        // 5. Movement on cadence — skipped if movementBlocked (frozen/stunned).
        phase += 1
        if !statusResult.movementBlocked && (state == .wander || state == .chase), phase % moveInterval == 0 {
            position = movementStepper.step(into: position, direction: &direction,
                                           movementPhase: &movementPhase,
                                           bounds: bounds, materialAt: materialAt,
                                           characterPosition: characterPosition, state: state)
        }

        // 6. Hazard damage at new position via applyDamage (cooldown-gated).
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

        // 7. Status periodic damage (burning/poisoned) via applyPeriodicDamage (skips status side effects).
        for (dmgType, amount) in statusResult.periodicDamageByType {
            let dmg = applyPeriodicDamage(amount, type: dmgType, source: .material)
            // No cooldown for status damage
            if !alive {
                result.died = true
                return result
            }
        }

        // 8. Contact evaluation after movement (unchanged).
        let contact = bodyCells.contains { characterBody.contains($0) }
        result.contact = contact
        result.attackBlocked = statusResult.attackBlocked
        if contact, state == .chase, !statusResult.attackBlocked {
            state = .attack
            stateTicks = 0
        } else if !contact, state == .attack {
            state = .chase
            stateTicks = 0
        }

        return result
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

        // Collect periodic damage from currently-active statuses BEFORE
        // decrementing, so the final tick (remainingTicks 1→0) still deals
        // its damage before the status expires.
        if let burning = statuses[.burning] {
            result.periodicDamageByType[.fire, default: 0] += burning.potency
        }
        if let poisoned = statuses[.poisoned] {
            result.periodicDamageByType[.poison, default: 0] += poisoned.potency
        }

        // Decrement durations and expire
        for status in CreatureStatus.allCases {
            if var effect = statuses[status] {
                if effect.remainingTicks > 0 {
                    effect.remainingTicks -= 1
                    if effect.remainingTicks == 0 {
                        statuses.remove(status)
                    } else {
                        statuses[status] = effect
                    }
                }
            }
        }

        // Material-derived status changes (from body scan)
        if materialScan.inWater {
            // Water clears burning, adds/refreshes wet(120)
            if statuses[.burning] != nil {
                statuses.remove(.burning)
            }
            statuses.apply(StatusEffect(status: .wet, remainingTicks: 120, source: .materialWater, potency: 0))
        }
        if materialScan.inIce {
            // Ice contact applies frost; frost-on-wet→frozen is handled in applyDamage
            // Only apply frozen if creature is already wet (matching the documented gate)
            if statuses[.wet] != nil {
                statuses.apply(StatusEffect(status: .frozen, remainingTicks: 180, source: .materialIce, potency: 0))
            }
        }

        // Determine movement/attack block (from post-tick status state)
        if statuses[.frozen] != nil {
            result.movementBlocked = true
            result.attackBlocked = true
        }
        if statuses[.stunned] != nil {
            result.movementBlocked = true
        }

        // Berserk doubles outgoing contact damage (handled in CaveRun)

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

        /// Creature material damage table. Acid is 1 here deliberately: player
        /// hazard damage is uniformly 1 (`CaveRun.hazardMaterialAt`), while
        /// `ChimeWarden.Hazard` uses 2 for acid/lava. Creature acid stays at 1
        /// so contact hazard damage matches the player-facing material rules.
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
                                      characterBody: Set<CellPosition>) {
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
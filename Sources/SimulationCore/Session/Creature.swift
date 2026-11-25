import Foundation

/// A deterministic, ground-bound hostile entity in a CaveRun session.
public struct Creature: Sendable {
    /// The kind of creature; maps to a `CreatureSpecies` catalog entry.
    public enum Kind: String, Equatable, Sendable {
        case crawler, basher, scuttler, bounder, skitter
        case emberwing, slimeskimmer, crystalstalker
    }

    /// AI state.
    public enum State: String, Equatable, Sendable {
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
    public var burning: Bool = false
    public var lastDamageSource: DamageSource? = nil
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
        lhs.damageCooldown == rhs.damageCooldown &&
        lhs.burning == rhs.burning &&
        lhs.lastDamageSource == rhs.lastDamageSource &&
        lhs.movementPhase == rhs.movementPhase
    }
}
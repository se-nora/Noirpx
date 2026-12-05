/// A small, fixed-tick character that collides with rock and sand.
public struct FixtureCharacter: Equatable, Sendable {
    public static let width = 5
    public static let height = 9
    public static let maximumStepHeight = 3

    /// Maximum levitation energy in ticks (0...maxLevitationEnergy).
    public static let maxLevitationEnergy = 180
    /// Levitation energy drained per tick while holding jump in the air.
    public static let levitationDrainPerTick = 1
    /// Levitation energy recharged per tick while grounded.
    public static let levitationRechargePerTick = 2
    /// Levitation thrust added per tick while holding jump (after gravity).
    /// Net +1 quarter-cell/tick climb when combined with gravity's −1.
    public static let levitationImpulsePerTick = 2
    /// Maximum upward vertical velocity while levitating (1 quarter-cell/tick,
    /// i.e. 0.25 cell/tick climb after the impulse counters gravity).
    public static let levitationClimbCap = 1

    /// Unique entity ID for the character (1 = player, >1 = other entities if used).
    public var id: UInt64 = 1

    public private(set) var position: CellPosition
    public private(set) var grounded = false
    internal var verticalVelocity = 0
    public private(set) var lastLandingImpactVelocity = 0
    internal var verticalRemainder = 0
    /// Y cell of the apex of the current free fall: the highest point since the
    /// character was last moving up or holding level (rising, levitation thrust,
    /// hover, or a ceiling bump), or the takeoff cell when it walked off a ledge.
    /// `nil` while grounded. Saved (`RunSaveState.characterFallStartY`) so a run
    /// restored mid-fall charges the whole fall.
    internal var fallStartY: Int? = nil
    /// True only on the tick the character landed: the stored `grounded` was
    /// false when `advance` started and is true when it ends, whatever caused it
    /// (a vertical collision, a sideways move onto a surface, or material moving
    /// under the character). This is the single landing event consumers read.
    /// Runtime-only, not saved.
    public private(set) var landedThisTick = false
    /// Cells fallen from the free-fall apex (`fallStartY`) to the landing cell,
    /// recorded on the most recent landing event. Runtime-only, not saved.
    public private(set) var lastLandingFallDistance = 0

    /// Current levitation energy in ticks (0...maxLevitationEnergy). Drains
    /// while holding jump airborne; recharges while grounded.
    public internal(set) var levitationEnergy = FixtureCharacter.maxLevitationEnergy

    // MARK: - Perk fields

    /// Fire immunity perk: when true, fire/lava/acid damage is nullified.
    public var perkFireImmunity = false

    /// Explosion immunity perk: when true, explosion damage is nullified.
    public var perkExplosionImmunity = false

    /// Extra levitation perk: multiplies max levitation energy by 1.5.
    public var perkExtraLevitationMultiplier: Double = 1.0

    /// Gold magnet perk: multiplies gold pickup radius by 2.0.
    public var perkGoldMagnetMultiplier: Double = 1.0

    /// Effective maximum levitation energy including perk multiplier.
    public var effectiveMaxLevitationEnergy: Int {
        Int((Double(FixtureCharacter.maxLevitationEnergy) * perkExtraLevitationMultiplier).rounded())
    }

    /// Camera center for viewport tracking (body center).
    public var cameraCenter: CellPosition {
        CellPosition(x: position.x + Self.width / 2, y: position.y + Self.height / 2)
    }

    /// All cells occupied by the character body.
    public var bodyCells: Set<CellPosition> {
        var cells: Set<CellPosition> = []
        for x in position.x..<position.x + Self.width {
            for y in position.y..<position.y + Self.height {
                cells.insert(CellPosition(x: x, y: y))
            }
        }
        return cells
    }

    public init() {
        position = CellPosition(x: -2, y: 6)
    }

    /// Public initializer for placing the character at a specific position.
    public init(position: CellPosition) {
        self.position = position
        self.grounded = false
        self.verticalVelocity = 0
        self.verticalRemainder = 0
        self.levitationEnergy = FixtureCharacter.maxLevitationEnergy
    }

    /// Internal restoring initializer for save decoding.
    /// fallStartY is the saved free-fall apex; nil while grounded.
    init(position: CellPosition, grounded: Bool, verticalVelocity: Int, verticalRemainder: Int, lastLandingImpactVelocity: Int = 0,
         levitationEnergy: Int = FixtureCharacter.maxLevitationEnergy, fallStartY: Int? = nil) {
        self.position = position
        self.grounded = grounded
        self.verticalVelocity = verticalVelocity
        self.verticalRemainder = verticalRemainder
        self.lastLandingImpactVelocity = lastLandingImpactVelocity
        self.levitationEnergy = levitationEnergy
        self.fallStartY = fallStartY
    }

    /// Advances after the material tick. Jump is a one-tick press, not a held state.
    ///
    /// Owns the one landing event: `landedThisTick` and `lastLandingFallDistance`
    /// (measured from the free-fall apex) are set here and nowhere else.
    public mutating func advance(snapshot: SimulationSnapshot, horizontal: Int, jump: Bool, heldJump: Bool = false) throws {
        // The stored state from the previous tick is the reference for both the
        // takeoff and the landing transition, so a sideways move or material that
        // puts the character on a surface before the vertical step still counts
        // as one landing.
        let wasGroundedBefore = grounded
        var impactVelocity = verticalVelocity
        landedThisTick = false

        let direction = horizontal.signum()
        if direction != 0 {
            if try !blocked(dx: direction, dy: 0, snapshot: snapshot) {
                position = CellPosition(x: position.x + direction, y: position.y)
            } else if try blocked(dx: 0, dy: -1, snapshot: snapshot) {
                try stepUp(direction: direction, snapshot: snapshot)
            }
        }

        grounded = try blocked(dx: 0, dy: -1, snapshot: snapshot)

        if grounded && verticalVelocity <= 0 {
            verticalVelocity = 0
            verticalRemainder = 0
        }
        if jump && grounded {
            verticalVelocity = 12
            grounded = false
        } else if !grounded {
            verticalVelocity = max(verticalVelocity - 1, -12)
            // Levitation: hold jump in the air to climb against gravity.
            // Gravity already applied −1; add +2 impulse → net +1 quarter-cell/tick,
            // capped at levitationClimbCap so the climb is a steady 0.25 cell/tick.
            // Levitation only engages after gravity naturally reduces velocity to <= climbCap.
            if heldJump && levitationEnergy > 0 && verticalVelocity <= Self.levitationClimbCap {
                levitationEnergy = max(levitationEnergy - Self.levitationDrainPerTick, 0)
                verticalVelocity = min(verticalVelocity + Self.levitationImpulsePerTick, Self.levitationClimbCap)
            }
            impactVelocity = verticalVelocity
        }
        // Recharge while grounded (after landing / while standing).
        if grounded && levitationEnergy < Self.maxLevitationEnergy {
            levitationEnergy = min(levitationEnergy + Self.levitationRechargePerTick, Self.maxLevitationEnergy)
        }

        // Takeoff (jump or walking off a ledge): record the cell Y before the
        // vertical move. Also covers a character that starts airborne with no
        // recorded origin (a fresh spawn or a restored save).
        if !grounded && fallStartY == nil {
            fallStartY = position.y
        }
        verticalRemainder += verticalVelocity
        let steps = verticalRemainder / 4
        verticalRemainder %= 4
        if steps != 0 {
            let direction = steps.signum()
            for _ in 0..<abs(steps) {
                if try blocked(dx: 0, dy: direction, snapshot: snapshot) {
                    if direction < 0 {
                        impactVelocity = verticalVelocity
                    }
                    verticalVelocity = 0
                    verticalRemainder = 0
                    break
                }
                position = CellPosition(x: position.x, y: position.y + direction)
            }
        }
        grounded = try blocked(dx: 0, dy: -1, snapshot: snapshot)

        if grounded {
            if !wasGroundedBefore {
                // The single landing event.
                lastLandingImpactVelocity = abs(impactVelocity)
                lastLandingFallDistance = max(0, (fallStartY ?? position.y) - position.y)
                landedThisTick = true
            }
            fallStartY = nil
        } else if verticalVelocity >= 0 {
            // Apex tracking: while rising, levitating, hovering, or stopped by a
            // ceiling, the fall has not started yet, so its origin moves here.
            // y grows upward.
            fallStartY = position.y
        }
    }

    public func contains(_ cell: CellPosition) -> Bool {
        cell.x >= position.x && cell.x < position.x + Self.width
            && cell.y >= position.y && cell.y < position.y + Self.height
    }

    private mutating func stepUp(direction: Int, snapshot: SimulationSnapshot) throws {
        var candidate = self
        for _ in 0..<Self.maximumStepHeight {
            if try candidate.blocked(dx: 0, dy: 1, snapshot: snapshot) { return }
            candidate.position = CellPosition(x: candidate.position.x, y: candidate.position.y + 1)
            if try !candidate.blocked(dx: direction, dy: 0, snapshot: snapshot) {
                candidate.position = CellPosition(x: candidate.position.x + direction, y: candidate.position.y)
                if try candidate.blocked(dx: 0, dy: -1, snapshot: snapshot) {
                    position = candidate.position
                }
                return
            }
        }
    }

    private func blocked(dx: Int, dy: Int, snapshot: SimulationSnapshot) throws -> Bool {
        let cells: [CellPosition]
        if dx != 0 {
            let x = dx > 0 ? position.x + Self.width : position.x - 1
            cells = (0..<Self.height).map { CellPosition(x: x, y: position.y + $0) }
        } else {
            let y = dy > 0 ? position.y + Self.height : position.y - 1
            cells = (0..<Self.width).map { CellPosition(x: position.x + $0, y: y) }
        }
        for cell in cells {
            if !Simulation.coordinateBounds.contains(cell.x) || !Simulation.coordinateBounds.contains(cell.y) {
                return true
            }
            if try snapshot.material(at: cell).blocksCharacter { return true }
        }
        return false
    }
}

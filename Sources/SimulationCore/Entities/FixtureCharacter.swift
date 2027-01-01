/// A small, fixed-tick character that collides with rock and sand.
public struct FixtureCharacter: Equatable, Sendable {
    public static let width = 7
    public static let height = 16
    public static let maximumStepHeight = 3

    /// Maximum levitation energy in ticks (0...maxLevitationEnergy).
    public static let maxLevitationEnergy = 180
    /// Levitation energy drained per tick while holding jump in the air.
    public static let levitationDrainPerTick = 1
    /// Levitation energy recharged per tick while grounded.
    public static let levitationRechargePerTick = 2
    /// Levitation thrust added per tick while holding jump (after gravity).
    /// Net +2 quarter-cells/tick when combined with gravity's −1.
    public static let levitationImpulsePerTick = 3
    /// Maximum upward vertical velocity while levitating (6 quarter-cells/tick,
    /// i.e. a 1.5 cells/tick climb).
    public static let levitationClimbCap = 6

    /// Fastest downward speed, in quarter-cells/tick, that is safe to land at.
    /// A fall no faster than this has not accumulated anything, so braking to it
    /// (levitation) discards the fall so far. A third of the terminal speed 12.
    public static let safeLandingSpeed = 4

    /// Liquid drag: a quarter of the chunk flow (64/256), Q8 cells per tick.
    static let liquidDragFactorQ8 = 64
    /// Largest liquid push per axis, quarter-cells per tick (4 qc = 1 cell).
    static let maxLiquidPush = 4

    /// Drag on one axis in Q8 cells per tick, clamped to +/- maxLiquidPush * 64.
    static func liquidDragQ8(flowQ8: Int) -> Int {
        let limit = maxLiquidPush * 64
        return min(max(flowQ8 * liquidDragFactorQ8 / 256, -limit), limit)
    }

    /// Unique entity ID for the character (1 = player, >1 = other entities if used).
    public var id: UInt64 = 1

    public private(set) var position: CellPosition
    public private(set) var grounded = false
    internal var verticalVelocity = 0
    public private(set) var lastLandingImpactVelocity = 0
    internal var verticalRemainder = 0
    /// Y cell where the current dangerous fall is measured from: the lowest point
    /// at which the character was still rising, hovering, or falling no faster
    /// than `safeLandingSpeed`, or the takeoff cell when it walked off a ledge.
    /// `nil` while grounded. Saved (`RunSaveState.characterFallStartY`) so a run
    /// restored mid-fall charges the whole fall.
    internal var fallStartY: Int? = nil
    /// True only on the tick the character landed: the stored `grounded` was
    /// false when `advance` started and is true when it ends, whatever caused it
    /// (a vertical collision, a sideways move onto a surface, or material moving
    /// under the character). This is the single landing event consumers read.
    /// Not in Cave saves; streamed run saves (`StreamedRunCodec`) keep it.
    public private(set) var landedThisTick = false
    /// Jump presses made in the last `JumpInputBuffer.windowTicks` ticks and not
    /// yet used. Part of equality; not in saves, snapshots or digests.
    private(set) var jumpBuffer = JumpInputBuffer()
    /// Cells from `fallStartY` down to the landing cell on the most recent
    /// landing: the distance fallen since the character was last airborne at or
    /// below `safeLandingSpeed` (at most about a cell for a braked landing).
    /// Not in Cave saves; streamed run saves (`StreamedRunCodec`) keep it.
    public private(set) var lastLandingFallDistance = 0
    /// Sub-cell liquid carry, Q8. Part of equality; not in saves, snapshots or
    /// digests; 0 after every restore or fresh construction.
    internal var liquidRemainderXQ8 = 0
    /// Sub-quarter-cell liquid carry, Q8 (64 = 1 qc). Same rules as X.
    internal var liquidRemainderYQ8 = 0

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

    /// Levitation master perk: multiplies max levitation energy by 3/2.
    public var perkLevitationMaster = false

    /// Gold magnet perk: multiplies gold pickup radius by 2.0.
    public var perkGoldMagnetMultiplier: Double = 1.0

    /// Effective maximum levitation energy including both levitation perks.
    public var effectiveMaxLevitationEnergy: Int {
        let base = Int((Double(FixtureCharacter.maxLevitationEnergy) * perkExtraLevitationMultiplier).rounded())
        return perkLevitationMaster ? base * 3 / 2 : base
    }

    /// Camera center for viewport tracking (body center).
    public var cameraCenter: CellPosition {
        CellPosition(x: position.x + Self.width / 2, y: position.y + Self.height / 2)
    }

    /// The cells occupied by the character body, as a rectangle.
    var bodyRect: CellRect {
        CellRect(minX: position.x, minY: position.y,
                 maxX: position.x + Self.width - 1, maxY: position.y + Self.height - 1)
    }

    /// All cells occupied by the character body. Builds a set on every call:
    /// code that runs every tick asks `bodyRect`.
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
    /// fallStartY is the saved fall origin; nil while grounded. Cave saves
    /// leave the landing event at its defaults; streamed run saves restore it.
    init(position: CellPosition, grounded: Bool, verticalVelocity: Int, verticalRemainder: Int, lastLandingImpactVelocity: Int = 0,
         levitationEnergy: Int = FixtureCharacter.maxLevitationEnergy, fallStartY: Int? = nil,
         landedThisTick: Bool = false, lastLandingFallDistance: Int = 0) {
        self.position = position
        self.grounded = grounded
        self.verticalVelocity = verticalVelocity
        self.verticalRemainder = verticalRemainder
        self.lastLandingImpactVelocity = lastLandingImpactVelocity
        self.levitationEnergy = levitationEnergy
        self.fallStartY = fallStartY
        self.landedThisTick = landedThisTick
        self.lastLandingFallDistance = lastLandingFallDistance
    }

    /// Drops every buffered jump press. Called by `CaveRun` while a status blocks
    /// movement, and by `StreamedRunSaveLimits.validateCharacter` on the copy it
    /// validates, because the buffer is not saved.
    mutating func clearJumpBuffer() {
        jumpBuffer.clear()
    }

    /// Drops the unsaved liquid carry (the save validator compares without it).
    internal mutating func clearLiquidRemainders() {
        liquidRemainderXQ8 = 0
        liquidRemainderYQ8 = 0
    }

    /// Advances after the material tick. Jump is a one-tick press, not a held
    /// state: a press is buffered for `JumpInputBuffer.windowTicks` character
    /// ticks and jumps on the first of them that finds the character grounded.
    ///
    /// Owns the one landing event: `landedThisTick` and `lastLandingFallDistance`
    /// (measured from `fallStartY`) are set here and nowhere else.
    public mutating func advance(snapshot: SimulationSnapshot, horizontal: Int, jump: Bool, heldJump: Bool = false) throws {
        jumpBuffer.record(jump)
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
        if grounded && jumpBuffer.consumeOldest() {
            verticalVelocity = 12
            grounded = false
        } else if !grounded {
            verticalVelocity = max(verticalVelocity - 1, -12)
            // Levitation: hold jump in the air to climb against gravity.
            // Gravity already applied −1; add +3 impulse → net +2 quarter-cells/tick,
            // capped at levitationClimbCap so the climb is a steady 1.5 cells/tick.
            // Levitation only engages after gravity naturally reduces velocity to <= climbCap.
            if heldJump && levitationEnergy > 0 && verticalVelocity <= Self.levitationClimbCap {
                levitationEnergy = max(levitationEnergy - Self.levitationDrainPerTick, 0)
                verticalVelocity = min(verticalVelocity + Self.levitationImpulsePerTick, Self.levitationClimbCap)
            }
            impactVelocity = verticalVelocity
            // A safe speed this tick discards the fall before the move, so a
            // braked touchdown on this very tick is charged nothing. Only while
            // airborne: a sideways move onto a ledge zeroes the velocity above
            // and must still charge the fall that led there.
            if verticalVelocity >= -Self.safeLandingSpeed {
                fallStartY = position.y
            }
        }
        // Recharge while grounded (after landing / while standing).
        if grounded && levitationEnergy < effectiveMaxLevitationEnergy {
            levitationEnergy = min(levitationEnergy + Self.levitationRechargePerTick, effectiveMaxLevitationEnergy)
        }

        // Takeoff (jump or walking off a ledge): record the cell Y before the
        // vertical move. Also covers a character that starts airborne with no
        // recorded origin (a fresh spawn or a restored save).
        if !grounded && fallStartY == nil {
            fallStartY = position.y
        }

        // Liquid current: while airborne (a jump tick included) with the body
        // centre in a liquid, a quarter of its chunk flow pushes the character
        // through the Q8 carries: X in whole cells without step-up, Y as whole
        // quarter-cells into verticalRemainder. verticalVelocity is untouched.
        if grounded {
            clearLiquidRemainders()
        } else {
            let flow = snapshot.liquidVelocity(at: CellPosition(
                x: position.x + Self.width / 2, y: position.y + Self.height / 2))
            let dragX = Self.liquidDragQ8(flowQ8: Int(flow.dx))
            let dragY = Self.liquidDragQ8(flowQ8: Int(flow.dy))
            liquidRemainderXQ8 = dragX == 0 ? 0 : liquidRemainderXQ8 + dragX
            let cellsX = liquidRemainderXQ8 / 256
            liquidRemainderXQ8 %= 256
            if cellsX != 0 {
                let sign = cellsX > 0 ? 1 : -1
                for _ in 0..<abs(cellsX) {
                    if try blocked(dx: sign, dy: 0, snapshot: snapshot) {
                        liquidRemainderXQ8 = 0
                        break
                    }
                    position = CellPosition(x: position.x + sign, y: position.y)
                }
            }
            liquidRemainderYQ8 = dragY == 0 ? 0 : liquidRemainderYQ8 + dragY
            verticalRemainder += liquidRemainderYQ8 / 64
            liquidRemainderYQ8 %= 64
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
                    liquidRemainderYQ8 = 0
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
        } else if verticalVelocity >= -Self.safeLandingSpeed {
            // While rising, hovering, stopped by a ceiling, or falling slowly
            // enough to land, nothing has accumulated, so the origin moves here.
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

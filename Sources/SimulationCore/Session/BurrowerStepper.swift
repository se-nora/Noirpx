/// Burrower stepper: the worm head digs into terrain ahead of it when the
/// target cell is diggable; otherwise it reverses direction like a ground
/// walker hitting a wall.
///
/// Does not support (canStand always false — worms are always underground).
/// Death rule: dies only if trapped in solid terrain with no diggable path.
public struct BurrowerStepper: Sendable {
    public let width: Int
    public let height: Int
    /// Max hardness this worm can excavate.
    public let digPower: Int

    public init(width: Int = 1, height: Int = 1, digPower: Int = 0) {
        self.width = width
        self.height = height
        self.digPower = digPower
    }
}

extension BurrowerStepper: CreatureMovementStepper {
    public func canStand(at p: CellPosition, bounds: ClosedRange<Int>,
                         materialAt: (CellPosition) -> Material) -> Bool {
        // Worms never "stand" on the surface — they tunnel through terrain.
        return true
    }

    public func deathRule(at p: CellPosition, bounds: ClosedRange<Int>,
                          materialAt: (CellPosition) -> Material) -> Bool {
        // Die if head cell is solid and cannot be dug.
        let mat = materialAt(p)
        return mat.blocksCharacter && !Material.isDiggable(mat, digPower: digPower)
    }

    public func step(into position: CellPosition, direction: inout Int, movementPhase: inout Int,
                     bounds: ClosedRange<Int>, materialAt: (CellPosition) -> Material,
                     characterPosition: CellPosition, state: Creature.State) -> CellPosition {
        _ = movementPhase
        var moveDirection = direction
        if state == .chase {
            let dx = characterPosition.x - position.x
            moveDirection = dx == 0 ? 0 : (dx > 0 ? 1 : -1)
            if moveDirection != 0 { direction = moveDirection }
        }
        guard moveDirection != 0 else { return position }

        let candidate = CellPosition(x: position.x + moveDirection, y: position.y)
        let mat = materialAt(candidate)
        if Material.isDiggable(mat, digPower: digPower) {
            return candidate
        }
        // Blocked by non-diggable terrain: reverse like hitting a wall.
        direction = -direction
        return position
    }
}

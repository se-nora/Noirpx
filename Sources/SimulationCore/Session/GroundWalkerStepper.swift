/// Ground walker stepper: replicates the original crawler movement exactly.
///
/// Dies when unsupported (current universal `canStand` death), walks on solid
/// floor, reverses at walls and ledges. Body dimensions are per-species.
public struct GroundWalkerStepper: Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

extension GroundWalkerStepper: CreatureMovementStepper {
    public func canStand(at p: CellPosition, bounds: ClosedRange<Int>,
                         materialAt: (CellPosition) -> Material) -> Bool {
        for dx in 0..<width {
            let x = p.x + dx
            guard bounds.contains(x) else { return false }
            guard materialAt(CellPosition(x: x, y: p.y - 1)).blocksCharacter else { return false }
            for dy in 0..<height where materialAt(CellPosition(x: x, y: p.y + dy)).blocksCharacter {
                return false
            }
        }
        return true
    }

    public func deathRule(at p: CellPosition, bounds: ClosedRange<Int>,
                          materialAt: (CellPosition) -> Material) -> Bool {
        !canStand(at: p, bounds: bounds, materialAt: materialAt)
    }

    public func step(into position: CellPosition, direction: inout Int, movementPhase: inout Int,
                     bounds: ClosedRange<Int>, materialAt: (CellPosition) -> Material,
                     characterPosition: CellPosition, state: Creature.State) -> CellPosition {
        _ = movementPhase
        var moveDirection = direction
        if state == .chase {
            let dx = characterCenter(characterPosition).x - center(position).x
            moveDirection = dx == 0 ? 0 : (dx > 0 ? 1 : -1)
            if moveDirection != 0 { direction = moveDirection }
        }
        guard moveDirection != 0 else { return position }

        let candidate = CellPosition(x: position.x + moveDirection, y: position.y)
        if canStand(at: candidate, bounds: bounds, materialAt: materialAt) {
            return candidate
        }
        // Reverse at a wall or ledge so the patrol does not stall.
        if state == .wander {
            direction = -direction
        }
        return position
    }

    private func characterCenter(_ position: CellPosition) -> CellPosition {
        CellPosition(x: position.x + FixtureCharacter.width / 2,
                     y: position.y + FixtureCharacter.height / 2)
    }

    private func center(_ position: CellPosition) -> CellPosition {
        CellPosition(x: position.x + width / 2, y: position.y + height / 2)
    }
}
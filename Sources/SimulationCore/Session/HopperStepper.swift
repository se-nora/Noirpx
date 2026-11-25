/// Hopper stepper: arcs forward on a fixed jump cadence, clears small gaps and
/// ledges, falls when unsupported, dies only when trapped in solid terrain.
public struct HopperStepper: Sendable {
    public let width: Int
    public let height: Int
    /// Ticks on the ground between hops.
    public let hopInterval: Int
    /// Fixed hop arc offsets (launch → apex → land).
    public let jumpArc: [CellPosition]
    /// Ticks a hopper may still hop after walking off a ledge (coyote time).
    public let coyoteTicks: Int

    public init(width: Int, height: Int, hopInterval: Int,
                jumpArc: [CellPosition]? = nil, coyoteTicks: Int = 0) {
        self.width = width
        self.height = height
        self.hopInterval = hopInterval
        self.jumpArc = jumpArc ?? Self.defaultJumpArc
        self.coyoteTicks = coyoteTicks
    }

    public static let defaultJumpArc: [CellPosition] = [
        CellPosition(x: 0, y: 1),   // launch: +1
        CellPosition(x: 0, y: 1),   // rise: +1 (apex +2)
        CellPosition(x: 0, y: 0),   // hold at apex
        CellPosition(x: 0, y: -1),  // descend: -1
        CellPosition(x: 0, y: -1),  // descend: -1 (back to ground level)
        CellPosition(x: 0, y: 0),   // settle
    ]
}

extension HopperStepper: CreatureMovementStepper {
    public func canStand(at p: CellPosition, bounds: ClosedRange<Int>,
                         materialAt: (CellPosition) -> Material) -> Bool {
        for dx in 0..<width {
            let x = p.x + dx
            guard bounds.contains(x) else { return false }
            guard materialAt(CellPosition(x: x, y: p.y - 1)).blocksCharacter else { return false }
        }
        return true
    }

    public func deathRule(at p: CellPosition, bounds: ClosedRange<Int>,
                          materialAt: (CellPosition) -> Material) -> Bool {
        // Trapped in solid: no empty cell in any adjacent direction.
        let neighbors = [
            CellPosition(x: p.x - 1, y: p.y), CellPosition(x: p.x + 1, y: p.y),
            CellPosition(x: p.x, y: p.y - 1), CellPosition(x: p.x, y: p.y + 1),
        ]
        return neighbors.allSatisfy { materialAt($0).blocksCharacter }
    }

    public func step(into position: CellPosition, direction: inout Int, movementPhase: inout Int,
                     bounds: ClosedRange<Int>, materialAt: (CellPosition) -> Material,
                     characterPosition: CellPosition, state: Creature.State) -> CellPosition {
        var pos = position
        _ = characterPosition
        _ = state

        if movementPhase < 0 {
            // Mid-hop: apply the fixed arc.
            let idx = jumpArc.count + movementPhase  // 0 at launch, count-1 at land
            guard idx >= 0, idx < jumpArc.count else {
                movementPhase = 0
                return pos
            }
            let delta = jumpArc[idx]
            pos = CellPosition(x: pos.x, y: pos.y + delta.y)
            // Horizontal travel during the hop (bound forward over gaps/ledges).
            if direction != 0 {
                let nx = pos.x + direction
                if bounds.contains(nx) { pos = CellPosition(x: nx, y: pos.y) }
            }
            movementPhase += 1
            return pos
        }

        // On ground (or coyote window): count toward the next hop.
        if canStand(at: pos, bounds: bounds, materialAt: materialAt) {
            movementPhase += 1
            if movementPhase == hopInterval {
                // Launch: apply first arc offset immediately.
                let delta = jumpArc[0]
                pos = CellPosition(x: pos.x, y: pos.y + delta.y)
                if direction != 0 {
                    let nx = pos.x + direction
                    if bounds.contains(nx) { pos = CellPosition(x: nx, y: pos.y) }
                }
                movementPhase = -jumpArc.count + 1
            }
            return pos
        }

        // Unsupported on ground: fall one cell this tick.
        movementPhase = 0
        return CellPosition(x: pos.x, y: pos.y - 1)
    }
}
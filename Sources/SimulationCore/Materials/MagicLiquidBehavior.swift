final class MagicLiquidBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    /// The turn on which it has used itself up; only turns that transform a
    /// neighbor count.
    private static let lastTurn: UInt8 = 8
    override var turnCountLimit: UInt8 { Self.lastTurn }
    private static let cycle: [Material: Material] = [
        .solid: .sand, .sand: .water, .water: .oil, .oil: .pitch,
        .pitch: .fire, .fire: .steam, .steam: .empty
    ]

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        let adjOffsets = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0),
                          (-1, 1), (0, 1), (1, 1)]
        let candidates = adjOffsets.map { CellPosition(x: source.x + $0.0, y: source.y + $0.1) }
            .filter { canVisit($0) }
            .filter { let m = material($0); return m != .empty && m != .magicLiquid }
        // Actually allow empty? cycle empty->empty; but goal says non-empty adjacent. Keep non-empty.
        guard !candidates.isEmpty else { return MaterialAction() }
        let index: Int
        if candidates.count == 1 {
            index = 0
        } else {
            let r = (direction > 0 ? 1 : 0) ^ (abs(source.x) + abs(source.y))
            index = r % candidates.count
        }
        let target = candidates[index]
        let currentMat = material(target)
        let newMat = Self.cycle[currentMat] ?? currentMat
        var state = thermal(source)
        state.turnCount = min(state.turnCount, Self.lastTurn - 1) + 1
        var action = MaterialAction()
        action.writes.append((target, newMat))
        action.moved.append(target)
        action.thermalWrites.append((target, nil))
        if state.turnCount >= Self.lastTurn {
            action.writes.append((source, .empty))
            action.moved.append(source)
            action.thermalWrites.append((source, nil))
        } else {
            action.thermalWrites.append((source, state))
        }
        return action
    }
}
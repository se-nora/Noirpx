final class AcidBehavior: LiquidMovementBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .oil && dy < 0
    }

    /// Acid dissolves materials with corrodibility == 1.
    /// Binary property replaces the old hardness threshold.
    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        let cardinals = [(0, -1), (-1, 0), (1, 0), (0, 1)]
        let candidates = cardinals.map { CellPosition(x: source.x + $0.0, y: source.y + $0.1) }
            .filter { (pos: CellPosition) in
                guard canVisit(pos) else { return false }
                let m = material(pos)
                return m != .empty && m.properties.phase != .liquid && m.properties.corrodibility == 1
            }
        let dissolve = !candidates.isEmpty
            && ((source.x & 3) == 0)
        if dissolve {
            let target = candidates[0]
            var action = MaterialAction()
            action.writes.append((source, .empty))
            action.writes.append((target, .empty))
            action.moved.append(source)
            action.moved.append(target)
            action.thermalWrites.append((source, .zero))
            action.thermalWrites.append((target, .zero))
            return action
        }
        return super.resolve(source: source, current: .acid, destinations: destinations,
                             direction: direction, maximumY: maximumY, canVisit: canVisit,
                             material: material, moved: moved, secondary: secondary,
                             thermal: thermal, rng: rng)
    }
}
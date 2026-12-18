final class AcidBehavior: LiquidMovementBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .oil && dy < 0
    }

    /// Acid dissolves materials with hardness less than acid's strength.
    /// Set high enough to dissolve solid (90) and corpse (20) per existing behavior
    /// and spec's hardness-scaled dissolution, while preserving resistance of
    /// denseRock (95), volcanicRock (85), glass (200), metal (255).
    private static let acidStrength: Int = 100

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
                return m != .empty && m.properties.phase != .liquid && m.hardness < Self.acidStrength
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
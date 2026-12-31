final class AcidBehavior: LiquidMovementBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .oil && dy < 0
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        let cardinals = [(0, -1), (-1, 0), (1, 0), (0, 1)]
        // One roll per turn, drawn at the first hardness-scaled neighbor.
        var roll: Int?
        for (dx, dy) in cardinals {
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(target) else { continue }
            let properties = material(target).properties
            switch properties.corrodibility {
            case MaterialProperties.Corrodibility.columnGated:
                guard source.x & 3 == 0 else { continue }
            case MaterialProperties.Corrodibility.hardnessScaled:
                let turnRoll = roll ?? Self.drawRoll(rng)
                roll = turnRoll
                guard turnRoll < properties.acidDissolveChance else { continue }
            default:
                continue
            }
            var action = MaterialAction()
            action.writes.append((source, .empty))
            action.writes.append((target, .empty))
            action.moved.append(source)
            action.moved.append(target)
            action.thermalWrites.append((source, nil))
            action.thermalWrites.append((target, nil))
            return action
        }
        return super.resolve(source: source, current: .acid, destinations: destinations,
                             direction: direction, maximumY: maximumY, canVisit: canVisit,
                             material: material, moved: moved, secondary: secondary,
                             thermal: thermal, ambient: ambient, rng: rng)
    }

    /// An 8-bit value from eight draws, most significant bit first.
    private static func drawRoll(_ rng: () -> Bool) -> Int {
        var roll = 0
        for _ in 0..<8 {
            roll = roll << 1 | (rng() ? 1 : 0)
        }
        return roll
    }
}
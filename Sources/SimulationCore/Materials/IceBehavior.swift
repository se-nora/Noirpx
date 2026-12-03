final class IceBehavior: MovingBehavior, @unchecked Sendable {
    override var hardness: Int { 40 }

    /// Heat threshold above which ice melts to water. One declaration point.
    static let meltThreshold: UInt16 = 50

    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
    override func offsets(direction: Int) -> [(Int, Int)] {
        [(0, -1), (direction, -1), (-direction, -1)]
    }
    override var acts: Bool { true }
    override var usesDirection: Bool { true }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var moved = moved
        let neighbors8 = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
        let hasHeatSource = neighbors8.contains { dx, dy in
            let t = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(t) else { return false }
            let m = material(t)
            if m == .fire || m == .lava { return true }
            return thermal(t).heat > Self.meltThreshold
        }
        var action = MaterialAction()
        if hasHeatSource {
            action.writes.append((source, .water))
            action.moved.append(source)
            action.thermalWrites.append((source, .zero))
            return action
        }
        let state = thermal(source)
        let canFreeze = state.heat == 0 && direction == 1 && ((source.x & 7) == 0)
        if canFreeze {
            let waterOffsets = [(0, -1), (-1, 0), (1, 0), (0, 1),
                                (-1, -1), (1, -1), (-1, 1), (1, 1)]
            let waterCandidates = waterOffsets.map {
                CellPosition(x: source.x + $0.0, y: source.y + $0.1)
            }.filter { canVisit($0) && material($0) == .water }
            if let target = waterCandidates.first {
                action.writes.append((target, .ice))
                action.moved.append(target)
                action.thermalWrites.append((target, .zero))
            }
        }
        moved.formUnion(action.moved)
        let movement = super.resolve(source: source, current: .ice, destinations: destinations,
                                     direction: direction, maximumY: maximumY, canVisit: canVisit,
                                     material: material, moved: moved,
                                     secondary: secondary, thermal: thermal, rng: rng)
        if movement.moved.isEmpty {
            action.thermalWrites.append((source, state))
        } else {
            for d in movement.moved { action.thermalWrites.append((d, state)) }
        }
        action.writes.append(contentsOf: movement.writes)
        action.moved.append(contentsOf: movement.moved)
        action.thermalTransfers.append(contentsOf: movement.thermalTransfers)
        return action
    }
}
/// Ice settles like a powder and melts on the turn it touches fire or lava, which
/// pays for it. Ice that does not move starts the freezing of water at rest below
/// 0 °C beside it; any other melting, and all else about freezing, is the heat
/// exchange pass's.
final class IceBehavior: MovingBehavior, @unchecked Sendable {
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
    override func offsets(direction: Int) -> MoveOffsets {
        MoveOffsets((0, -1), (direction, -1), (-direction, -1))
    }
    override var acts: Bool { true }
    override var usesDirection: Bool { true }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        if let melting = ContactHeat.meltingAction(source: source, current: .ice, canVisit: canVisit,
                                                   material: material, thermal: thermal) {
            return melting
        }
        let movement = super.resolve(source: source, current: .ice, destinations: destinations,
                                     direction: direction, maximumY: maximumY, canVisit: canVisit,
                                     material: material, moved: moved,
                                     secondary: secondary, thermal: thermal, ambient: ambient, rng: rng)
        guard movement.moved.isEmpty else { return movement }
        var action = MaterialAction(restingThermalWrite: (source, thermal(source)))
        if let water = Self.freezingStart(beside: source, canVisit: canVisit, material: material,
                                          thermal: thermal, ambient: ambient) {
            action.thermalWrites.append((water.position, water.state))
        }
        return action
    }

    /// The first neighbour, in the order down, left, right, up, that is water at
    /// rest below 0 °C, with the state in which it has begun to freeze.
    ///
    /// The heat exchange pass does not look at a cell at rest, so in a cave below
    /// 0 °C nothing else would start it. Its new state is off rest, and the pass
    /// goes on from there. Cold water that is off rest is in the pass's care
    /// already, so where water rests above 0 °C this never acts.
    private static func freezingStart(beside source: CellPosition, canVisit: (CellPosition) -> Bool,
                                      material: (CellPosition) -> Material,
                                      thermal: (CellPosition) -> ThermalCellState, ambient: Int16)
        -> (position: CellPosition, state: ThermalCellState)? {
        guard let edge = ThermalPropertyTable.rows[Int(Material.water.rawValue)].cooling,
              ambient < edge.temperature else { return nil }
        for (dx, dy) in [(0, -1), (-1, 0), (1, 0), (0, 1)] {
            let position = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(position), material(position) == .water else { continue }
            let state = thermal(position)
            guard state.isAtRest(ambient: ambient) else { continue }
            let started = ThermalPhase.adding(0, to: .water, state: state, nucleated: true)
            // No level is cold enough to turn water to ice at once.
            guard started.material == .water else { continue }
            return (position, started.state)
        }
        return nil
    }
}

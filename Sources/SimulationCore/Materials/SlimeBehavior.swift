final class SlimeBehavior: MovingBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func canDisplace(_ material: Material, dy: Int) -> Bool { false }
    override func offsets(direction: Int) -> MoveOffsets {
        direction >= 0
            ? MoveOffsets((0, -1), (1, 0), (-1, 0))
            : MoveOffsets((0, -1), (-1, 0), (1, 0))
    }

    override func movesThisTurn(source: CellPosition, thermal: (CellPosition) -> ThermalCellState) -> Bool {
        nextTurn(after: thermal(source)).moves
    }

    /// Slime counts its turns as heat and may move only when the count is a
    /// multiple of its viscosity.
    private func nextTurn(after previous: ThermalCellState) -> (state: ThermalCellState, moves: Bool) {
        var state = previous
        state.heat = state.heat == .max ? .max : state.heat + 1
        return (state, state.heat % UInt16(properties.viscosity) == 0)
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        let (state, moves) = nextTurn(after: thermal(source))
        if !moves {
            return MaterialAction(restingThermalWrite: (source, state))
        }
        let action = super.resolve(source: source, current: .slime, destinations: destinations,
                                   direction: direction, maximumY: maximumY, canVisit: canVisit,
                                   material: material, moved: moved, secondary: secondary,
                                   thermal: thermal, rng: rng)
        if action.moved.isEmpty {
            return MaterialAction(restingThermalWrite: (source, state))
        }
        var result = action
        for d in action.moved { result.thermalWrites.append((d, state)) }
        return result
    }
}
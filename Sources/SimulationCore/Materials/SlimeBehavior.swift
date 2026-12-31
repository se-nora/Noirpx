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

    override var turnCountLimit: UInt8 { properties.viscosity }

    /// Slime counts its turns up to its viscosity, then starts over; it may
    /// move only on the turn that starts over.
    private func nextTurn(after previous: ThermalCellState) -> (state: ThermalCellState, moves: Bool) {
        var state = previous
        state.turnCount = previous.turnCount >= turnCountLimit - 1 ? 0 : previous.turnCount + 1
        return (state, state.turnCount == 0)
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        let (state, moves) = nextTurn(after: thermal(source))
        if !moves {
            return MaterialAction(restingThermalWrite: (source, state))
        }
        let action = super.resolve(source: source, current: .slime, destinations: destinations,
                                   direction: direction, maximumY: maximumY, canVisit: canVisit,
                                   material: material, moved: moved, secondary: secondary,
                                   thermal: thermal, ambient: ambient, rng: rng)
        if action.moved.isEmpty {
            return MaterialAction(restingThermalWrite: (source, state))
        }
        var result = action
        for d in action.moved { result.thermalWrites.append((d, state)) }
        return result
    }
}
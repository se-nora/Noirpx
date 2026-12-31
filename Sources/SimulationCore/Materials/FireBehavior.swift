final class FireBehavior: FlameBehavior, @unchecked Sendable {
    /// Fire created by explosion conversion: as hot as any fire and burning immediately.
    static let explosionFireThermalState = ThermalCellState(
        temperature: ThermalCellState.temperature(celsius: 770), isBurning: true)

    /// Turns a flame burns.
    private static let lifetime: UInt16 = 32

    /// Temperature below which a flame disappears.
    private static let extinctionTemperature = ThermalCellState.temperature(celsius: 170)

    /// Whether a flame has paid away its heat. Only boiling and melting by touch
    /// cost it any, about four cells in all.
    static func isSpent(_ state: ThermalCellState) -> Bool { state.temperature < extinctionTemperature }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var action = MaterialAction()
        var state = thermal(source)
        state.fireElapsed = state.fireElapsed == .max ? .max : state.fireElapsed + 1
        if let water = destinations.first(where: { isCardinal($0, to: source) && material($0) == .water }),
           let price = ContactHeat.warmingPrice(of: .water, state: thermal(water)),
           let steam = ContactHeat.boiled(thermal(water), price: price),
           let paid = ContactHeat.adding(-price, to: .fire, state: state) {
            // Fire + water creates steam at water position; fire pays, remains and ages.
            state = paid.state
            action.writes.append((water, .steam))
            action.moved.append(water)
            action.thermalWrites.append((water, steam))
            action.phaseChange = .quenched
        } else {
            spread(destinations: destinations, age: state.fireElapsed, canVisit: canVisit, material: material,
                   thermal: thermal, moved: moved, action: &action)
        }
        if state.fireElapsed >= Self.lifetime || Self.isSpent(state) {
            action.writes.append((source, .empty))
        } else {
            action.thermalWrites.append((source, state))
        }
        return action
    }
}

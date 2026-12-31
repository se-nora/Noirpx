/// Coal and wood. A water neighbor quenches them like any flammable, but a
/// burning cell lights every cardinal neighbor its own temperature reaches at once,
/// an unlit cell at its ignition point lights itself, and an unlit cell does not
/// cool on its own turn.
class SolidFuelBehavior: FlammableBehavior, @unchecked Sendable {
    override var coolsUnlit: Bool { false }

    override func burn(source: CellPosition, state: ThermalCellState, destinations: [CellPosition],
                       canVisit: (CellPosition) -> Bool, material: (CellPosition) -> Material,
                       thermal: (CellPosition) -> ThermalCellState, moved: MovedTracker,
                       action: inout MaterialAction) {
        let lit = ThermalCellState(temperature: state.temperature, isBurning: true)
        for target in destinations where isCardinal(target, to: source) && !thermal(target).isBurning {
            if let threshold = material(target).properties.combustion?.ignitionThreshold,
               ContactHeat.ignites(material(target), state: lit, threshold: threshold) {
                action.thermalWrites.append((target, lit))
            }
        }
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var action = super.resolve(source: source, current: current, destinations: destinations,
                                   direction: direction, maximumY: maximumY, canVisit: canVisit,
                                   material: material, moved: moved, secondary: secondary,
                                   thermal: thermal, ambient: ambient, rng: rng)
        let state = thermal(source)
        if state.isBurning {
            if action.writes.contains(where: { $0.0 == source && $0.1 == .empty }) { action.moved.append(source) }
        } else if action.moved.isEmpty, let ignitionThreshold,
                  ContactHeat.ignites(self.material, state: state, threshold: ignitionThreshold),
                  cardinalWater(of: source, in: destinations, material: material) == nil {
            action.thermalWrites.append((source, ThermalCellState(temperature: state.temperature, isBurning: true)))
        }
        return action
    }
}

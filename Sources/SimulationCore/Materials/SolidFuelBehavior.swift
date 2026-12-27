/// Coal and wood. A water neighbor quenches them like any flammable, but a
/// burning cell lights every cardinal neighbor its own heat reaches at once, an
/// unlit cell at its ignition threshold lights itself, and unlit heat does not cool.
class SolidFuelBehavior: FlammableBehavior, @unchecked Sendable {
    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var state = thermal(source)
        if state.isBurning || state.heat > 0,
           destinations.contains(where: { isCardinal($0, to: source) && material($0) == .water }) {
            return super.resolve(source: source, current: current, destinations: destinations,
                                 direction: direction, maximumY: maximumY, canVisit: canVisit,
                                 material: material, moved: moved, secondary: secondary,
                                 thermal: thermal, rng: rng)
        }
        var action = MaterialAction()
        if state.isBurning {
            state.burnElapsed = state.burnElapsed == .max ? .max : state.burnElapsed + 1
            for target in destinations where isCardinal(target, to: source) && !thermal(target).isBurning {
                if let threshold = material(target).properties.combustion?.ignitionThreshold,
                   threshold <= state.heat {
                    action.thermalWrites.append((target, ThermalCellState(heat: state.heat, isBurning: true)))
                }
            }
            if state.burnElapsed >= burnoutAge {
                action.writes.append((source, .empty))
                action.moved.append(source)
                action.thermalWrites.append((source, .zero))
            } else {
                action.thermalWrites.append((source, state))
            }
        } else if let ignitionThreshold, state.heat >= ignitionThreshold {
            action.thermalWrites.append((source, ThermalCellState(heat: state.heat, isBurning: true)))
        }
        return action
    }
}

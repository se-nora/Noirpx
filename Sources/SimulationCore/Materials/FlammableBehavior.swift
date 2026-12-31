class FlammableBehavior: FlameBehavior, @unchecked Sendable {
    /// Burning turns before burnout: the row's combustion burnoutAge.
    final var burnoutAge: UInt16 {
        guard let combustion = properties.combustion else {
            preconditionFailure("\(material) is stepped as flammable but its row has no combustion")
        }
        return combustion.burnoutAge
    }
    /// What a burning cell does to its neighbours on its turn; `state` has the new age.
    func burn(source: CellPosition, state: ThermalCellState, destinations: [CellPosition],
              canVisit: (CellPosition) -> Bool, material: (CellPosition) -> Material,
              thermal: (CellPosition) -> ThermalCellState, moved: MovedTracker, action: inout MaterialAction) {
        spread(destinations: destinations, age: state.burnElapsed, canVisit: canVisit, material: material,
               thermal: thermal, moved: moved, action: &action)
    }

    /// Whether an unlit cell gives heat to its surroundings on its material turn.
    var coolsUnlit: Bool { true }

    final func cardinalWater(of source: CellPosition, in destinations: [CellPosition],
                             material: (CellPosition) -> Material) -> CellPosition? {
        destinations.first { isCardinal($0, to: source) && material($0) == .water }
    }

    /// Heat offered to a cell that touches water boils that water instead: the
    /// giver owes the boil price, the cell goes out and keeps its heat.
    override func receiveHeat(at target: CellPosition, state: ThermalCellState, energy: Int,
                              canVisit: (CellPosition) -> Bool,
                              material: (CellPosition) -> Material,
                              thermal: (CellPosition) -> ThermalCellState) -> (action: MaterialAction, cost: Int) {
        let neighbors = super.destinations(source: target, direction: 0, canVisit: canVisit, material: material)
        if let water = cardinalWater(of: target, in: neighbors, material: material) {
            let price = ContactHeat.warmingPrice(of: .water, state: thermal(water)) ?? 0
            if let action = quenching(water, waterState: thermal(water), price: price, source: target, state: state,
                                      remaining: ContactHeat.storedEnergy(of: self.material, state: state)) {
                return (action, price)
            }
        }
        return super.receiveHeat(at: target, state: state, energy: energy,
                                 canVisit: canVisit, material: material, thermal: thermal)
    }

    private func quenching(_ water: CellPosition, waterState: ThermalCellState, price: Int, source: CellPosition,
                           state: ThermalCellState, remaining: Int) -> MaterialAction? {
        guard let ignitionThreshold,
              let result = ContactHeat.extinguished(self.material, state: state, threshold: ignitionThreshold,
                                                    remaining: remaining, water: waterState, price: price) else {
            return nil
        }
        return MaterialAction(writes: [(water, .steam)], moved: [water, source],
                              thermalWrites: [(water, result.steam), (source, result.state)],
                              phaseChange: .quenched)
    }

    /// The turn of a cell that touches `water`. A burning one always boils it and
    /// goes out; combustion adds what its heat lacks, so it never ends below the
    /// ambient temperature. A hot unlit one boils it only when its heat above
    /// ambient covers the price; else nil.
    private func contactQuench(_ water: CellPosition, waterState: ThermalCellState, source: CellPosition,
                               state: ThermalCellState, ambientEnergy: Int) -> MaterialAction? {
        guard let price = ContactHeat.warmingPrice(of: .water, state: waterState) else { return nil }
        let stored = ContactHeat.storedEnergy(of: self.material, state: state)
        guard state.isBurning || stored - ambientEnergy >= price else { return nil }
        return quenching(water, waterState: waterState, price: price, source: source, state: state,
                         remaining: max(ambientEnergy, stored - price))
    }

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
        // What the cell stores at the temperature of its surroundings.
        let ambientEnergy = Int(properties.thermal.heatCapacity) * Int(ambient)
        // Water takes priority: the source neither spreads nor chars this turn.
        if let water = cardinalWater(of: source, in: destinations, material: material),
           let quench = contactQuench(water, waterState: thermal(water), source: source, state: state,
                                      ambientEnergy: ambientEnergy) {
            return quench
        }
        if state.isBurning, let ignitionThreshold,
           !ContactHeat.ignites(self.material, state: state, threshold: ignitionThreshold) {
            state.isBurning = false
            action.thermalWrites.append((source, state))
        }
        if state.isBurning {
            state.burnElapsed = state.burnElapsed == .max ? .max : state.burnElapsed + 1
            burn(source: source, state: state, destinations: destinations, canVisit: canVisit,
                 material: material, thermal: thermal, moved: moved, action: &action)
            if state.burnElapsed >= burnoutAge {
                action.writes.append((source, .empty))
            } else {
                action.thermalWrites.append((source, state))
            }
        } else if coolsUnlit {
            let excess = ContactHeat.storedEnergy(of: self.material, state: state) - ambientEnergy
            if excess > 0,
               let cooled = ContactHeat.adding(-min(ContactHeat.unit, excess), to: self.material, state: state) {
                action.ambientThermalWrite = (source, cooled.state)
            }
        }
        return action
    }
}
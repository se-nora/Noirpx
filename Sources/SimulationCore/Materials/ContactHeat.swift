/// Energy that changes hands by touch on a cell's material turn: what heating,
/// boiling and melting a neighbour cost, and who pays. Conduction is the heat
/// exchange pass's work, not this.
///
/// Every change goes through `ThermalPhase.outcome`, so a giver's loss is the
/// taker's gain. The named sources are fire and burning cells: a flame's gift
/// to a flammable is free, and combustion makes up what a burning cell lacks.
enum ContactHeat {
    /// Energy of one unit of `Combustion.ignitionThreshold` and of blast heat.
    static let unit = 40
    /// Energy one heating by lava or a flame gives a flammable cell.
    static let gift = 40 * unit
    /// A flammable lights this far below its ignition point, so that the little
    /// energy it lost by conduction between two gifts does not cost another turn.
    static let ignitionTolerance = unit / 2
    /// Lava left with at most this much energy above hardening after a boil
    /// gives it to the same steam and hardens.
    static let lastBoilLimit = 256

    /// Energy the cell holds as temperature and latent heat, without the phase offset.
    static func storedEnergy(of material: Material, state: ThermalCellState) -> Int {
        ThermalPhase.energy(of: material, state: state)
            - Int(ThermalPropertyTable.rows[Int(material.rawValue)].phaseOffset)
    }

    /// The cell after `energy` flowed into it; nil when it cannot hold the result.
    static func adding(_ energy: Int, to material: Material, state: ThermalCellState) -> ThermalPhase.Outcome? {
        ThermalPhase.outcome(adding: energy, to: material, state: state, nucleated: false,
                             rows: ThermalPropertyTable.rows)
    }

    /// Energy that takes the cell through its change on warming; nil for a
    /// material without one.
    static func warmingPrice(of material: Material, state: ThermalCellState) -> Int? {
        let row = ThermalPropertyTable.rows[Int(material.rawValue)]
        guard let edge = row.warming else { return nil }
        return Int(row.heatCapacity) * Int(edge.temperature) + Int(edge.latentHeat)
            - storedEnergy(of: material, state: state)
    }

    /// The steam a water cell becomes when it takes its boil price and `excess`.
    static func boiled(_ water: ThermalCellState, price: Int, excess: Int = 0) -> ThermalCellState? {
        guard let outcome = adding(price + excess, to: .water, state: water), outcome.material == .steam else {
            return nil
        }
        return outcome.state
    }

    // MARK: - Flammables

    /// Energy above which a flammable of this ignition threshold is alight.
    static func ignitionEnergy(threshold: UInt16) -> Int { Int(threshold) * unit }

    static func ignites(_ material: Material, state: ThermalCellState, threshold: UInt16) -> Bool {
        storedEnergy(of: material, state: state) >= ignitionEnergy(threshold: threshold) - ignitionTolerance
    }

    /// A flammable put out by the water cell it boils: unlit, `burnElapsed` kept,
    /// left with `remaining` energy but at least one unit below its ignition
    /// point. What is above that goes into the steam on top of `price`.
    static func extinguished(_ material: Material, state: ThermalCellState, threshold: UInt16, remaining: Int,
                             water: ThermalCellState, price: Int) -> (state: ThermalCellState, steam: ThermalCellState)? {
        let kept = min(remaining, ignitionEnergy(threshold: threshold) - unit)
        guard let outcome = adding(kept - storedEnergy(of: material, state: state), to: material, state: state),
              let steam = boiled(water, price: price, excess: remaining - kept) else { return nil }
        var unlit = outcome.state
        unlit.isBurning = false
        return (unlit, steam)
    }

    // MARK: - Melting by touch

    /// The turn of an ice or permafrost cell that touches fire or lava: it melts
    /// and the first such neighbour pays. nil when it touches none.
    static func meltingAction(source: CellPosition, current: Material, canVisit: (CellPosition) -> Bool,
                              material: (CellPosition) -> Material,
                              thermal: (CellPosition) -> ThermalCellState) -> MaterialAction? {
        for (dx, dy) in FlameBehavior.neighborOffsets {
            let payer = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(payer) else { continue }
            let payerMaterial = material(payer)
            guard payerMaterial == .fire || payerMaterial == .lava else { continue }
            let state = thermal(source)
            guard let price = warmingPrice(of: current, state: state),
                  let melted = adding(price, to: current, state: state),
                  let paid = adding(-price, to: payerMaterial, state: thermal(payer)) else { return nil }
            var action = MaterialAction(writes: [(source, melted.material)], moved: [source],
                                        thermalWrites: [(source, melted.state)], phaseChange: .melted)
            if payerMaterial == .fire, FireBehavior.isSpent(paid.state) {
                action.writes.append((payer, .empty))
                action.moved.append(payer)
            } else {
                if paid.material != payerMaterial {
                    action.writes.append((payer, paid.material))
                    action.moved.append(payer)
                }
                action.thermalWrites.append((payer, paid.state))
            }
            return action
        }
        return nil
    }
}

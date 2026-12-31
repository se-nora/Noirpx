/// Energy arithmetic of one cell: the only code that turns exchanged energy into
/// temperature, latent heat and phase changes. Pure, integer only and exact:
/// `energy(of:state:)` of the result is that of the input plus the energy added.
///
/// The edges come from the material's `ThermalProperties`. At an edge the
/// temperature stands still while latent heat fills; a change back needs the
/// whole latent heat to flow back first.
enum ThermalPhase {
    /// The outcome of adding energy to a cell.
    struct Outcome: Equatable {
        var material: Material
        var state: ThermalCellState
        /// The phase changes in order. Two at most: energy of one sign passes
        /// ice, water and steam, and no material has more phases.
        var firstChange: PhaseChangeKind? = nil
        var secondChange: PhaseChangeKind? = nil

        var changeCount: Int { (firstChange == nil ? 0 : 1) + (secondChange == nil ? 0 : 1) }
    }

    /// The cell's energy: capacity x temperature + latent heat + the phase
    /// offset of its material. 0 for an empty cell.
    static func energy(of material: Material, state: ThermalCellState) -> Int {
        guard material != .empty else { return 0 }
        let row = ThermalPropertyTable.rows[Int(material.rawValue)]
        return Int(row.heatCapacity) * Int(state.temperature) + Int(state.latentHeat) + Int(row.phaseOffset)
    }

    /// The cell after `energy` flowed into it (out of it when negative).
    /// `nucleated` says whether it touches ice, beside which water freezes at
    /// 0 °C instead of -10 °C.
    ///
    /// Traps when the cell cannot hold the result (see `outcome`): energy is
    /// never dropped silently. An empty cell takes no energy.
    static func adding(_ energy: Int, to material: Material, state: ThermalCellState,
                       nucleated: Bool = false) -> (material: Material, state: ThermalCellState) {
        guard let result = outcome(adding: energy, to: material, state: state, nucleated: nucleated,
                                   rows: ThermalPropertyTable.rows) else {
            preconditionFailure("\(material) cannot take \(energy) energy units on top of \(state)")
        }
        return (result.material, result.state)
    }

    /// `adding` for a caller that must handle a result the cell cannot hold.
    ///
    /// A temperature past the Int16 range stays at the limit and the excess stays
    /// in `latentHeat`, so the energy is exact there too. nil when the latent heat
    /// leaves the Int16 range as well, or for energy into an empty cell.
    @inline(__always)
    static func outcome(adding energy: Int, to material: Material, state: ThermalCellState, nucleated: Bool,
                        rows: UnsafePointer<ThermalProperties>) -> Outcome? {
        var result = Outcome(material: material, state: state)
        guard material != .empty else { return energy == 0 ? result : nil }
        var total = Int(rows[Int(material.rawValue)].heatCapacity) * Int(state.temperature)
            + Int(state.latentHeat) + energy
        while true {
            let row = rows[Int(result.material.rawValue)]
            let capacity = Int(row.heatCapacity)
            if let edge = row.warming {
                let excess = total - capacity * Int(edge.temperature)
                if excess >= 0 {
                    guard excess >= Int(edge.latentHeat) else {
                        result.state.temperature = edge.temperature
                        result.state.latentHeat = Int16(excess)
                        return result
                    }
                    change(&result, through: edge)
                    total = Int(rows[Int(edge.product.rawValue)].heatCapacity) * Int(edge.temperature)
                        + excess - Int(edge.latentHeat)
                    continue
                }
            }
            if let edge = row.cooling {
                let missing = capacity * Int(edge.temperature) - total
                if missing >= 0, startsCooling(edge, total: total, capacity: capacity, nucleated: nucleated) {
                    guard missing >= Int(edge.latentHeat) else {
                        result.state.temperature = edge.temperature
                        result.state.latentHeat = Int16(-missing)
                        return result
                    }
                    change(&result, through: edge)
                    total = Int(rows[Int(edge.product.rawValue)].heatCapacity) * Int(edge.temperature)
                        - (missing - Int(edge.latentHeat))
                    continue
                }
            }
            // Rounds toward zero, so the remainder has the temperature's sign.
            let temperature = max(Int(Int16.min), min(Int(Int16.max), total / capacity))
            guard let latentHeat = Int16(exactly: total - capacity * temperature) else { return nil }
            result.state.temperature = Int16(temperature)
            result.state.latentHeat = latentHeat
            return result
        }
    }

    /// Whether a cooling edge the cell has reached acts yet.
    @inline(__always)
    private static func startsCooling(_ edge: ThermalProperties.PhaseEdge, total: Int, capacity: Int,
                                      nucleated: Bool) -> Bool {
        guard !nucleated, let supercooled = edge.unnucleatedTemperature else { return true }
        return total <= capacity * Int(supercooled)
    }

    /// Replaces the material; the vertical drag count belongs to steam alone.
    @inline(__always)
    private static func change(_ result: inout Outcome, through edge: ThermalProperties.PhaseEdge) {
        result.material = edge.product
        result.state.steamDragPhase = 0
        precondition(result.secondChange == nil, "more than two phase changes in one step")
        if result.firstChange == nil {
            result.firstChange = edge.kind
        } else {
            result.secondChange = edge.kind
        }
    }
}

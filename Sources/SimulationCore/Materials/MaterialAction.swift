/// Action produced by a material behavior's `resolve` for one cell this tick.
struct MaterialAction {
    var verticalMove: MaterialVerticalMove? = nil
    var writes: [(CellPosition, Material)] = []
    var moved: [CellPosition] = []
    var thermalTransfers: [(source: CellPosition, destination: CellPosition)] = []
    /// Thermal states to store after `writes`: nil is the start state of the
    /// material then in the cell, a value is stored exactly.
    var thermalWrites: [(CellPosition, ThermalCellState?)] = []
    /// Thermal state of an acting cell that stays in place, stored inline.
    /// Applied as a thermal write, after `thermalWrites`, with the same meaning.
    var restingThermalWrite: (CellPosition, ThermalCellState?)? = nil
    /// Cooling of an unlit cell to its surroundings, stored inline: applied as a
    /// thermal write after `restingThermalWrite`, and only while cells exchange
    /// heat with their surroundings.
    var ambientThermalWrite: (CellPosition, ThermalCellState)? = nil
    var motionWrites: [(CellPosition, MaterialMotionState)] = []
    /// Explosion requests produced by this cell's behavior this tick.
    /// Drained by Simulation.advance() after the material pass, before the tick is published.
    var explosions: [ExplosionInput] = []
    /// The temperature-driven conversion this action reports, if any. Lava that
    /// heats several wet flammable cells in one turn reports one.
    var phaseChange: PhaseChangeKind? = nil

    /// Adds the movement of the cell at `source` to its reaction: the states the
    /// reaction stores for `source` go to the cell it moves to.
    mutating func append(movement: MaterialAction, of source: CellPosition) {
        if let destination = movement.thermalTransfers.first?.destination {
            for index in thermalWrites.indices where thermalWrites[index].0 == source {
                thermalWrites[index].0 = destination
            }
            if ambientThermalWrite?.0 == source { ambientThermalWrite?.0 = destination }
        }
        writes.append(contentsOf: movement.writes)
        moved.append(contentsOf: movement.moved)
        thermalTransfers.append(contentsOf: movement.thermalTransfers)
    }
}

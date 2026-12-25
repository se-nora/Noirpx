/// Action produced by a material behavior's `resolve` for one cell this tick.
struct MaterialAction {
    var verticalMove: MaterialVerticalMove? = nil
    var writes: [(CellPosition, Material)] = []
    var moved: [CellPosition] = []
    var thermalTransfers: [(source: CellPosition, destination: CellPosition)] = []
    var thermalWrites: [(CellPosition, ThermalCellState)] = []
    /// Thermal state of an acting cell that stays in place, stored inline.
    /// Applied as a thermal write, after `thermalWrites`.
    var restingThermalWrite: (CellPosition, ThermalCellState)? = nil
    var motionWrites: [(CellPosition, MaterialMotionState)] = []
    /// Explosion requests produced by this cell's behavior this tick.
    /// Drained by Simulation.advance() after the material pass, before the tick is published.
    var explosions: [ExplosionInput] = []
}
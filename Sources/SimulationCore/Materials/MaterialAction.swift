struct MaterialVerticalMove {
    let source: CellPosition
    let destination: CellPosition
    let direction: Int
    let stepCount: Int
    let material: Material
    let motion: MaterialMotionState
    let thermalState: ThermalCellState
}

/// Action produced by a material behavior's `resolve` for one cell this tick.
struct MaterialAction {
    var verticalMove: MaterialVerticalMove? = nil
    var writes: [(CellPosition, Material)] = []
    var moved: [CellPosition] = []
    var thermalTransfers: [(source: CellPosition, destination: CellPosition)] = []
    var thermalWrites: [(CellPosition, ThermalCellState)] = []
    var motionWrites: [(CellPosition, MaterialMotionState)] = []
    /// Explosion requests produced by this cell's behavior this tick.
    /// Drained by Simulation.advance() after the material pass, before the tick is published.
    var explosions: [ExplosionInput] = []
}
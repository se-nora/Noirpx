/// A cell relocation through verified-empty space in one column.
struct MaterialVerticalMove {
    let source: CellPosition
    let destination: CellPosition
    let direction: Int
    let stepCount: Int
    let material: Material
    let motion: MaterialMotionState
    let thermalState: ThermalCellState
}

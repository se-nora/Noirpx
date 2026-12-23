/// Where a falling cell stopped this tick.
struct FallStop: Equatable {
    /// The cell a splash of this stop plays at.
    let position: CellPosition
    /// The cell below the stop, before any write of the stopping action.
    let liquidCell: CellPosition
    /// The cell stopped without leaving its source cell.
    let isInPlace: Bool
    /// False when the cell left its column, so it never entered what lies below it.
    let canSplash: Bool
}

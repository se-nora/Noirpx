/// One open body of liquid in a cavern floor, in grid indices (row `gy - 1` is
/// below row `gy`).
struct CaveBasin: Equatable {
    enum Kind {
        /// Cut into the rock of a level floor.
        case pool
        /// Filled into a hollow the cave already had.
        case puddle
    }

    let kind: Kind
    let liquid: Material
    let band: Int
    /// Keys (`gy * width + gx`) of the liquid.
    let cells: Set<Int>
    /// Grid columns the liquid spans.
    let columns: ClosedRange<Int>
    /// Grid rows the liquid spans; the upper bound is the surface row.
    let rows: ClosedRange<Int>
    /// Keys of the glass around the liquid; empty unless acid or magic liquid.
    let lining: Set<Int>
}

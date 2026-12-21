/// The interior pattern of a cave structure; generation wraps it in a one-cell
/// solid ring. Both dimensions are odd so the pattern centers on one cell.
struct CaveStructureTemplate: Equatable, Sendable {
    /// Interior materials, top row first (`rows[0]` is the highest grid row).
    let rows: [[Material]]

    /// Columns on each side of the center column.
    var halfWidth: Int { (rows[0].count - 1) / 2 }
    /// Rows above and below the center row.
    var halfHeight: Int { (rows.count - 1) / 2 }
}

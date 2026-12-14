/// How a creature tick sees the world's cells: the material a creature walks
/// on, and whether a creature may write a cell (excavation, remains, a shot's
/// origin or a blast's centre). Passed by value, so it never holds the
/// simulation that the tick mutates.
protocol CreatureCells {
    /// The material a creature sees at `position`.
    func material(at position: CellPosition, in simulation: Simulation) -> Material
    /// Whether a creature may write `position`.
    func acceptsWrite(at position: CellPosition, in simulation: Simulation) -> Bool
}

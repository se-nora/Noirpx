/// A recipe matched at one offset of the grid.
public struct RecipePlacement: Equatable, Sendable {
    public let recipe: Recipe
    /// Grid indices the shape occupies, ascending.
    public let cells: [Int]
}

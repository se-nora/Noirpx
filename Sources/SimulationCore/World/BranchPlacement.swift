/// Geometry of a placed branch.
public struct BranchPlacement: Equatable, Sendable, Hashable {
    /// Connection point on the main cave/shaft network.
    public let anchor: CellPosition
    /// Corridor cells (empty, 3 cells wide).
    public let corridorCells: Set<Int>
    /// Reward room interior cells (empty).
    public let roomCells: Set<Int>
    /// Reward room wall cells (solid).
    public let wallCells: Set<Int>
    /// Center of the reward room.
    public let roomCenter: CellPosition
    /// Type of reward room.
    public let type: BranchType
}
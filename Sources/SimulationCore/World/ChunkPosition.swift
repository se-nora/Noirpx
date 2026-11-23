public struct ChunkPosition: Hashable, Sendable {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    /// Create a ChunkPosition from a CellPosition by dividing by the chunk size (64).
    /// Delegates to SimulationGrid.locate to keep coordinate math in one place.
    public init(cell: CellPosition) {
        let (chunk, _) = SimulationGrid.locate(cell)
        self.x = chunk.x
        self.y = chunk.y
    }
}

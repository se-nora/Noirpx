/// A creature territory of the streamed world: a square of chunks around a
/// center, with the waypoints inside it.
public struct TerritoryComponent: Equatable, Sendable {
    public let center: ChunkPosition
    /// Chunks from the center to each side: the square's side is
    /// `2 * radius + 1` chunks.
    public let radius: Int
    /// Cells inside `cells`, in draw order.
    public let waypoints: [CellPosition]

    public init(center: ChunkPosition, radius: Int = 1, waypoints: [CellPosition]) {
        precondition(radius >= 0, "radius must not be negative")
        self.center = center
        self.radius = radius
        self.waypoints = waypoints
    }

    /// The chunks of the square.
    public var chunks: ChunkRegion {
        ChunkRegion(x: center.x - radius ... center.x + radius, y: center.y - radius ... center.y + radius)
    }

    /// The cells of the square.
    public var cells: CellRect {
        let region = chunks
        let size = SimulationGrid.chunkSize
        return CellRect(minX: region.x.lowerBound * size, minY: region.y.lowerBound * size,
                        maxX: (region.x.upperBound + 1) * size - 1, maxY: (region.y.upperBound + 1) * size - 1)
    }

    public func contains(_ chunk: ChunkPosition) -> Bool {
        chunks.contains(chunk)
    }
}

/// An inclusive rectangular region in chunk coordinates.
public struct ChunkRegion: Equatable, Sendable {
    public let x: ClosedRange<Int>
    public let y: ClosedRange<Int>

    public init(x: ClosedRange<Int>, y: ClosedRange<Int>) {
        self.x = x
        self.y = y
    }

    /// Number of chunk columns in the rectangle.
    public var width: Int { x.count }

    /// Number of chunk rows in the rectangle.
    public var height: Int { y.count }

    /// Total number of chunk slots in the rectangle.
    public var chunkCount: Int { x.count * y.count }

    /// All chunk positions in the region, row-major (y outer, x inner).
    public var positions: [ChunkPosition] {
        var result: [ChunkPosition] = []
        for y in self.y {
            for x in self.x {
                result.append(ChunkPosition(x: x, y: y))
            }
        }
        return result
    }

    public func contains(_ position: ChunkPosition) -> Bool {
        x.contains(position.x) && y.contains(position.y)
    }
}
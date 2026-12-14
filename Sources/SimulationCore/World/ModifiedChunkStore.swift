/// In-memory store of evicted simulation chunks that an external write
/// (command, dig, explosion, projectile, debris, rigid body, thermal write)
/// touched while they were resident. Chunks changed only by the material pass
/// are not stored: they regenerate from the generator when they return.
///
/// Holds only non-resident chunks; a chunk moves out of the store when it is
/// reinstalled. Entries are normalized (empty cells carry no thermal or
/// motion state); an externally emptied chunk is stored as all-empty content.
///
/// The store is bounded: past `bound` chunks, `revertOverflow(focusChunk:)`
/// forgets the stored chunk farthest from the focus (ties to the earliest
/// stored), which then regenerates unflagged when it returns.
public struct ModifiedChunkStore: Equatable, Sendable {
    /// The bound of every shipped streamed world.
    public static let shippedBound = 2_048
    /// Buffer bytes of one stored chunk: per cell a material, a thermal state,
    /// a velocity and a travel remainder (4,096 × 19 = 77,824).
    public static let bytesPerStoredChunk = SimulationGrid.cellCount
        * (MemoryLayout<Material>.stride + MemoryLayout<ThermalCellState>.stride
            + MemoryLayout<Int32>.stride + MemoryLayout<Int32>.stride)
    /// Buffer bytes of a store at the shipped bound (159,383,552, 152 MiB).
    public static let maximumPayloadBytes = shippedBound * bytesPerStoredChunk

    /// Most chunks the store holds after `revertOverflow(focusChunk:)`.
    public let bound: Int
    public private(set) var chunks: [ChunkPosition: ChunkSnapshot]
    /// Stored positions, oldest first.
    public private(set) var order: [ChunkPosition]
    /// Chunks reverted (forgotten) over the bound so far; saturates at Int.max.
    public private(set) var revertedCount: Int

    /// An empty store with the shipped bound.
    public init() {
        self.init(bound: Self.shippedBound)
    }

    /// An empty store with `bound`.
    init(bound: Int) {
        self.init(bound: bound, ordered: [], revertedCount: 0)
    }

    /// A store holding `ordered` (oldest first) within `bound`, after
    /// `revertedCount` reverts. The caller validated every argument.
    init(bound: Int, ordered: [ChunkSnapshot], revertedCount: Int) {
        precondition(bound >= 0, "negative store bound \(bound)")
        precondition(ordered.count <= bound, "\(ordered.count) stored chunks exceed the bound \(bound)")
        precondition(revertedCount >= 0, "negative reverted count \(revertedCount)")
        self.bound = bound
        self.revertedCount = revertedCount
        chunks = [:]
        order = []
        order.reserveCapacity(ordered.count)
        for chunk in ordered {
            insert(chunk)
        }
    }

    public var count: Int { chunks.count }

    /// Buffer bytes of the stored chunks.
    public var storedPayloadBytes: Int { count * Self.bytesPerStoredChunk }

    public func chunk(at position: ChunkPosition) -> ChunkSnapshot? {
        chunks[position]
    }

    /// Stores `chunk` as the newest; its position must not be stored already.
    mutating func insert(_ chunk: ChunkSnapshot) {
        precondition(chunks[chunk.position] == nil, "chunk \(chunk.position) is already stored")
        chunks[chunk.position] = chunk
        order.append(chunk.position)
    }

    mutating func remove(at position: ChunkPosition) -> ChunkSnapshot? {
        guard let removed = chunks.removeValue(forKey: position) else { return nil }
        if let index = order.firstIndex(of: position) {
            order.remove(at: index)
        }
        return removed
    }

    /// While more than `bound` chunks are stored, forgets the one with the
    /// greatest Chebyshev chunk distance from `focusChunk`, the earliest
    /// stored on a tie. Returns the forgotten positions in revert order.
    @discardableResult
    mutating func revertOverflow(focusChunk: ChunkPosition) -> [ChunkPosition] {
        var reverted: [ChunkPosition] = []
        while order.count > bound {
            var farthestIndex = 0
            var farthestDistance = Self.distance(order[0], focusChunk)
            for index in order.indices.dropFirst() {
                let distance = Self.distance(order[index], focusChunk)
                if distance > farthestDistance {
                    farthestIndex = index
                    farthestDistance = distance
                }
            }
            let position = order.remove(at: farthestIndex)
            chunks[position] = nil
            if revertedCount < Int.max {
                revertedCount += 1
            }
            reverted.append(position)
        }
        return reverted
    }

    private static func distance(_ position: ChunkPosition, _ center: ChunkPosition) -> Int {
        max(abs(position.x - center.x), abs(position.y - center.y))
    }
}

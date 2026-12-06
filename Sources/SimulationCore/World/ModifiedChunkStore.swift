/// In-memory store of evicted simulation chunks that an external write
/// (command, dig, explosion, projectile, debris, rigid body, thermal write)
/// touched while they were resident. Chunks changed only by the material pass
/// are not stored: they regenerate from the generator when they return.
///
/// Holds only non-resident chunks; a chunk moves out of the store when it is
/// reinstalled. Entries are normalized (empty cells carry no thermal or
/// motion state); an externally emptied chunk is stored as all-empty content.
public struct ModifiedChunkStore: Equatable, Sendable {
    public private(set) var chunks: [ChunkPosition: ChunkSnapshot] = [:]

    public init() {}

    public var count: Int { chunks.count }

    public func chunk(at position: ChunkPosition) -> ChunkSnapshot? {
        chunks[position]
    }

    /// Stores `chunk`; its position must not be stored already.
    mutating func insert(_ chunk: ChunkSnapshot) {
        precondition(chunks[chunk.position] == nil, "chunk \(chunk.position) is already stored")
        chunks[chunk.position] = chunk
    }

    mutating func remove(at position: ChunkPosition) -> ChunkSnapshot? {
        chunks.removeValue(forKey: position)
    }
}

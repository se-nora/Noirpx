import Foundation

/// Incremental snapshot published alongside the full `SimulationSnapshot`.
/// Contains only the chunks that changed this tick, the chunks that were
/// deallocated (removed), and the full validity set of active chunk positions.
///
/// The `dirty` array is sorted by (chunkY, chunkX) for deterministic order.
/// `removed` and `allKeys` are sets (order does not matter).
public struct IncrementalSnapshot: Sendable {
    /// Chunks that changed this tick, fresh copies from live `SimulationChunk` data.
    /// Sorted by (chunkY, chunkX) for deterministic replay.
    public let dirty: [ChunkSnapshot]

    /// Chunk positions deallocated this tick (occupiedCount reached 0).
    public let removed: Set<ChunkPosition>

    /// Validity set: positions of all active chunks after this tick.
    /// The renderer can use this to know which chunks are currently alive.
    public let allKeys: Set<ChunkPosition>
}

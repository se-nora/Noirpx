import Foundation
import SimulationCore

/// CPU-testable plan for updating a chunk atlas from an `IncrementalSnapshot`.
///
/// Decides which chunk positions to evict, which dirty chunks to upload, and
/// which keys to retain — without touching Metal. Used by `MetalRenderer` to
/// drive `ChunkAtlas`, and unit-testable in `GamePresentationTests`.
public struct ChunkAtlasPlanner: Sendable {
    /// Positions to remove from the atlas.
    public let evict: Set<ChunkPosition>
    /// Chunks to (re)upload into the atlas.
    public let upload: [ChunkSnapshot]
    /// Positions to keep in the atlas (union of allKeys and visible chunks).
    public let retain: Set<ChunkPosition>

    public init(evict: Set<ChunkPosition>, upload: [ChunkSnapshot], retain: Set<ChunkPosition>) {
        self.evict = evict
        self.upload = upload
        self.retain = retain
    }

    /// Plans an incremental atlas update.
    ///
    /// - Parameters:
    ///   - removed: Chunk positions deallocated this tick.
    ///   - dirty: Chunks that changed this tick.
    ///   - allKeys: All active chunk positions after this tick.
    ///   - currentKeys: Positions currently present in the atlas.
    ///   - visibleRegion: Chunks intersecting the current viewport (kept even if
    ///     absent from `allKeys`, as a safety net).
    /// - Returns: A plan with evict/upload/retain sets.
    public static func plan(
        removed: Set<ChunkPosition>,
        dirty: [ChunkSnapshot],
        allKeys: Set<ChunkPosition>,
        currentKeys: Set<ChunkPosition>,
        visibleRegion: ChunkRegion
    ) -> ChunkAtlasPlanner {
        let visibleKeys = Set(visibleRegion.positions)
        // Evict: removed chunks, plus any atlas key no longer in allKeys
        // (world shrink / restart). Visible chunks are kept as a safety net.
        let retain = allKeys.union(visibleKeys)
        let evict = removed.union(currentKeys.subtracting(retain))
        return ChunkAtlasPlanner(
            evict: evict,
            upload: dirty,
            retain: retain
        )
    }
}

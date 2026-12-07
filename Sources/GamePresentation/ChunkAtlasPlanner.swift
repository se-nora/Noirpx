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
    /// Positions to keep in the atlas (union of allKeys and visible chunks, or
    /// with a residency mask, the held resident chunks).
    public let retain: Set<ChunkPosition>
    /// Visible chunks the world does not hold as resident (draw as an unloaded
    /// fill). Always empty without a residency mask.
    public let unloaded: Set<ChunkPosition>

    public init(
        evict: Set<ChunkPosition>,
        upload: [ChunkSnapshot],
        retain: Set<ChunkPosition>,
        unloaded: Set<ChunkPosition> = []
    ) {
        self.evict = evict
        self.upload = upload
        self.retain = retain
        self.unloaded = unloaded
    }

    /// Plans an incremental atlas update.
    ///
    /// - Parameters:
    ///   - removed: Chunk positions deallocated this tick.
    ///   - dirty: Chunks that changed this tick.
    ///   - allKeys: All active chunk positions after this tick.
    ///   - currentKeys: Positions currently present in the atlas.
    ///   - visibleRegion: Chunks intersecting the current viewport (kept even if
    ///     absent from `allKeys`, as a safety net). Ignored for retention when
    ///     `residentChunks` is given.
    ///   - residentChunks: The chunks a streamed world holds as resident, or
    ///     nil for a world without a residency mask (Cave Run). With a mask a
    ///     chunk is retained only if the snapshot holds it, it is resident and
    ///     it was not removed this tick; visible chunks outside the mask are
    ///     reported in `unloaded`.
    /// - Returns: A plan with evict/upload/retain sets.
    public static func plan(
        removed: Set<ChunkPosition>,
        dirty: [ChunkSnapshot],
        allKeys: Set<ChunkPosition>,
        currentKeys: Set<ChunkPosition>,
        visibleRegion: ChunkRegion,
        residentChunks: Set<ChunkPosition>? = nil
    ) -> ChunkAtlasPlanner {
        let visibleKeys = Set(visibleRegion.positions)
        if let mask = residentChunks {
            let held = allKeys.intersection(mask)
            let retain = held.subtracting(removed)
            return ChunkAtlasPlanner(
                evict: removed.union(currentKeys.subtracting(retain)),
                upload: dirty.filter { held.contains($0.position) },
                retain: retain,
                unloaded: visibleKeys.subtracting(mask)
            )
        }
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

import SimulationCore

/// Paints visible chunks the streamed world does not hold as resident.
///
/// A distinct dark magenta, so an unloaded chunk reads differently from the
/// cave background, an empty resident chunk and every material.
public enum UnloadedChunkFill {
    public static let rgba: (UInt8, UInt8, UInt8, UInt8) = (0x2b, 0x0d, 0x2b, 0xff)

    /// The visible chunks to paint with the unloaded fill.
    ///
    /// - Without `worldBounds`, every chunk of `viewport.visibleChunks` that
    ///   is not in `residentChunks`.
    /// - With `worldBounds`, only chunks intersecting both the view and the
    ///   bounds count: the safe-area band past a world edge (the rows above a
    ///   streamed world, chunk row 0 and up) is never resident and must show
    ///   the background, not the fill.
    /// - With `worldBounds` disjoint from the view, no chunk.
    ///
    /// "Unloaded" is `ChunkAtlasPlanner.plan(...).unloaded` over that region.
    public static func unloadedChunks(
        viewport: FixtureViewport,
        worldBounds: FixtureViewport.CellRange?,
        residentChunks: Set<ChunkPosition>
    ) -> Set<ChunkPosition> {
        let region: ChunkRegion
        if let worldBounds {
            guard let clipped = viewport.visibleChunks(clippedTo: worldBounds) else { return [] }
            region = clipped
        } else {
            region = viewport.visibleChunks
        }
        return ChunkAtlasPlanner.plan(
            removed: [],
            dirty: [],
            allKeys: [],
            currentKeys: [],
            visibleRegion: region,
            residentChunks: residentChunks
        ).unloaded
    }

    /// Fills the viewport pixels covered by each of `chunks` with `rgba`.
    ///
    /// `pixels` is `columns` x `rows` RGBA, row 0 = top. The projection matches
    /// the atlas composite loop in `MetalRenderer`; chunks are clipped to the
    /// viewport, and chunks fully outside it are skipped.
    public static func apply(
        to pixels: inout [UInt8],
        columns: Int,
        rows: Int,
        cameraX: Int,
        cameraY: Int,
        chunks: Set<ChunkPosition>
    ) {
        let chunkSize = Simulation.chunkWidth
        guard columns > 0, rows > 0, pixels.count >= columns * rows * 4 else { return }
        for chunk in chunks {
            let dstX = chunk.x * chunkSize - cameraX + columns / 2
            let dstY = rows / 2 - chunk.y * chunkSize - chunkSize + cameraY
            let minX = max(0, dstX)
            let maxX = min(columns, dstX + chunkSize)
            let minY = max(0, dstY)
            let maxY = min(rows, dstY + chunkSize)
            guard minX < maxX, minY < maxY else { continue }
            for row in minY..<maxY {
                var offset = (row * columns + minX) * 4
                for _ in minX..<maxX {
                    pixels[offset] = rgba.0
                    pixels[offset + 1] = rgba.1
                    pixels[offset + 2] = rgba.2
                    pixels[offset + 3] = rgba.3
                    offset += 4
                }
            }
        }
    }
}

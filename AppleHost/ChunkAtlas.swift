import Foundation
import Metal
import MetalKit
import GamePresentation
import SimulationCore

/// Resident per-chunk texture atlas for incremental Metal rendering.
///
/// Maintains a 64x64 `MTLTexture` (`.rgba8Unorm`, shared storage) per
/// `ChunkPosition`, plus a CPU pixel buffer for each chunk so the viewport
/// composite can read atlas pixels without a GPU readback.
///
/// All methods are main-thread confined; `MetalRenderer` owns the atlas and
/// calls `update` once per frame.
final class ChunkAtlas {
    /// Chunk texture size in texels (matches `Simulation.chunkWidth`).
    static let chunkSize = Simulation.chunkWidth

    private let device: MTLDevice

    /// GPU textures, one per chunk position.
    private var textures: [ChunkPosition: MTLTexture] = [:]
    /// CPU pixel buffers (64*64*4 = 16384 bytes each), top-to-bottom.
    private var pixelBuffers: [ChunkPosition: [UInt8]] = [:]

    /// Chunk positions currently present in the atlas.
    var positions: Set<ChunkPosition> { Set(textures.keys) }

    /// Number of textures in the atlas.
    var count: Int { textures.count }

    init(device: MTLDevice) {
        self.device = device
    }

    /// Returns the resident texture for `position`, creating a 64x64
    /// `.rgba8Unorm` private-storage texture on first encounter.
    func textureForChunk(at position: ChunkPosition) -> MTLTexture {
        if let existing = textures[position] {
            return existing
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: Self.chunkSize,
            height: Self.chunkSize,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        // `.shared` so `replace(region:)` can upload CPU pixel buffers directly;
        // `.private` textures reject CPU writes.
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            preconditionFailure("Could not create 64x64 chunk atlas texture for \(position)")
        }
        textures[position] = texture
        return texture
    }

    /// Uploads a 64x64 RGBA8 pixel buffer into the chunk's atlas texture via
    /// a partial `replace(region:)` covering the full 64x64 region.
    /// `bytesPerRow` must be `Self.chunkSize * 4` (= 256).
    func uploadChunk(pixels: [UInt8], to position: ChunkPosition) {
        precondition(pixels.count == Self.chunkSize * Self.chunkSize * 4,
                     "Chunk atlas pixels must be \(Self.chunkSize * Self.chunkSize * 4) bytes, got \(pixels.count)")
        let texture = textureForChunk(at: position)
        pixelBuffers[position] = pixels
        pixels.withUnsafeBytes { bytes in
            texture.replace(
                region: MTLRegionMake2D(0, 0, Self.chunkSize, Self.chunkSize),
                mipmapLevel: 0,
                withBytes: bytes.baseAddress!,
                bytesPerRow: Self.chunkSize * 4
            )
        }
    }

    /// Returns the CPU pixel buffer for `position`, if present.
    func pixelBuffer(for position: ChunkPosition) -> [UInt8]? {
        pixelBuffers[position]
    }

    /// Returns the atlas texture for `position`, if present.
    func texture(at position: ChunkPosition) -> MTLTexture? {
        textures[position]
    }

    /// Removes the chunk's texture and CPU buffer from the atlas.
    /// Marks the texture purgeable/volatile so the OS can reclaim it (iOS only).
    func evict(position: ChunkPosition) {
        if let texture = textures.removeValue(forKey: position) {
            #if os(iOS)
            _ = texture.setPurgeableState(.volatile)
            #endif
        }
        pixelBuffers.removeValue(forKey: position)
    }

    /// Keeps only the positions `ChunkAtlasPlanner` retains, evicting
    /// everything else. Called every frame after an incremental update.
    /// Without a residency mask that is the union of `allKeys` and
    /// `visibleRegion`; with one (streamed run) only chunks in both `allKeys`
    /// and `residentChunks`, even inside the visible region.
    func retainOnly(
        allKeys: Set<ChunkPosition>,
        visibleRegion: ChunkRegion,
        residentChunks: Set<ChunkPosition>? = nil
    ) {
        let keep = ChunkAtlasPlanner.plan(
            removed: [],
            dirty: [],
            allKeys: allKeys,
            currentKeys: positions,
            visibleRegion: visibleRegion,
            residentChunks: residentChunks
        ).retain
        for position in textures.keys where !keep.contains(position) {
            evict(position: position)
        }
    }

    /// Applies an `IncrementalSnapshot`: evicts removed chunks, then
    /// rasterizes + uploads each dirty chunk via the `rasterize` closure.
    /// Chunks in `allKeys` but not `dirty` keep their existing texture.
    ///
    /// - Parameter rasterize: Closure matching `FixturePixels.rasterizeChunk`
    ///   (`(ChunkSnapshot, UInt64) -> [UInt8]`). Returns 16384 bytes per chunk.
    func update(
        _ incremental: IncrementalSnapshot,
        frame: UInt64,
        rasterize: (ChunkSnapshot, UInt64) -> [UInt8]
    ) {
        // 1. Evict removed chunks.
        for position in incremental.removed {
            evict(position: position)
        }

        // 2. Rasterize + upload each dirty chunk.
        for chunk in incremental.dirty {
            let pixels = rasterize(chunk, frame)
            uploadChunk(pixels: pixels, to: chunk.position)
        }
    }

    /// Clears all textures and rebuilds from the given chunks (full resync).
    func resync(chunks: [ChunkSnapshot], frame: UInt64,
                rasterize: (ChunkSnapshot, UInt64) -> [UInt8]) {
        textures.removeAll(keepingCapacity: true)
        pixelBuffers.removeAll(keepingCapacity: true)
        for chunk in chunks {
            let pixels = rasterize(chunk, frame)
            uploadChunk(pixels: pixels, to: chunk.position)
        }
    }

    /// Clears the entire atlas (used for full resync fallback).
    func clear() {
        for position in textures.keys {
            evict(position: position)
        }
    }
}

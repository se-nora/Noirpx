import Foundation
import SimulationCore

/// Renders materials using the MaterialAtlas for color lookup.
/// Matches FixturePixels.rasterizeFromRenderFrame material logic exactly
/// for byte-for-byte headless parity with static materials.
public struct MaterialPass: RenderPass {
    private let atlas: MaterialAtlas
    private let cpuFallback: MaterialPassCPU
    
    public init(atlas: MaterialAtlas = MaterialAtlas()) {
        self.atlas = atlas
        self.cpuFallback = MaterialPassCPU(atlas: atlas)
    }
    
    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        // In headless mode (no Metal device), delegate to CPU fallback
        // which uses MaterialAtlas for deterministic sampling.
        if context.device == nil {
            let pixels = cpuFallback.execute(
                viewport: context.viewport,
                frame: frame,
                camera: context.camera,
                snapshot: context.snapshot
            )
            let pixelCount = context.viewport.columns * context.viewport.rows
            // Count rendered chunks from snapshot
            var renderedChunks = 0
            if let snapshot = context.snapshot {
                let visibleChunks = context.viewport.visibleChunks
                for chunk in snapshot.chunks.fullChunks where visibleChunks.contains(chunk.position) {
                    var chunkVisible = false
                    for material in chunk.cells where material != .empty {
                        chunkVisible = true
                        break
                    }
                    if chunkVisible { renderedChunks += 1 }
                }
            }
            return LayerOutput(pixels: pixels, renderedChunks: renderedChunks, drawCalls: 1)
        }
        
        // GPU mode: return empty pixels; MetalRenderer will handle GPU rendering
        // using MaterialPass.metal shader directly.
        let pixelCount = context.viewport.columns * context.viewport.rows
        return LayerOutput(
            pixels: [UInt8](repeating: 0, count: pixelCount * 4),
            renderedChunks: 0,
            drawCalls: 0
        )
    }
}
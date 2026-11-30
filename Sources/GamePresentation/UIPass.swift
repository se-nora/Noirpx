import Foundation

/// UI overlay pass. Currently a no-op stub returning fully transparent output.
/// Future: DisplayListRaster overlay.
public struct UIPass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let pixelCount = context.viewport.columns * context.viewport.rows
        return LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), renderedChunks: 0, drawCalls: 0)
    }
}
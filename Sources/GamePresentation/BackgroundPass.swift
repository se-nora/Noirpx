import Foundation

/// Clears the framebuffer to the background color (0xff1f140f).
public struct BackgroundPass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let pixelCount = context.viewport.columns * context.viewport.rows
        // 0xff1f140f little-endian = R=0x0f, G=0x14, B=0x1f, A=0xff
        var pixels = [UInt8](repeating: 0, count: pixelCount * 4)
        for i in 0..<pixelCount {
            pixels[i * 4]     = 0x0f  // R
            pixels[i * 4 + 1] = 0x14  // G
            pixels[i * 4 + 2] = 0x1f  // B
            pixels[i * 4 + 3] = 0xff  // A
        }
        return LayerOutput(pixels: pixels, renderedChunks: 0, drawCalls: 1)
    }
}
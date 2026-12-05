import Foundation

/// UI layer (layer 6) of the CPU render graph: always fully transparent.
///
/// The HUD, menus, and loading screen are pixel art that needs whole-number
/// magnification, so the host rasterizes them at `HUDCanvas` resolution and
/// composites them on the GPU (`MetalRenderer`), independent of the cell-grid
/// layers produced here. A cell-grid layer cannot hold them without the
/// stretching the canvas exists to avoid, so this pass only keeps the layer
/// slot so `RenderLayer.ui` stays the last layer of the graph.
public struct UIPass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let pixelCount = context.viewport.columns * context.viewport.rows
        return LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), renderedChunks: 0, drawCalls: 0)
    }
}

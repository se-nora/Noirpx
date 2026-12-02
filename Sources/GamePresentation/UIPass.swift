import Foundation

/// UI overlay pass. Renders the loading screen when `loadingProgress` is provided,
/// otherwise returns fully transparent output.
public struct UIPass: RenderPass {
    public let loadingProgress: LoadingScreenInput?

    public init(loadingProgress: LoadingScreenInput? = nil) {
        self.loadingProgress = loadingProgress
    }

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let pixelCount = context.viewport.columns * context.viewport.rows

        guard let progress = loadingProgress else {
            return LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), renderedChunks: 0, drawCalls: 0)
        }

        let list = LoadingScreen.displayList(
            width: context.viewport.columns,
            height: context.viewport.rows,
            input: progress
        )
        let pixels = DisplayListRaster.overlay(list)
        return LayerOutput(pixels: pixels, renderedChunks: 0, drawCalls: 1)
    }
}
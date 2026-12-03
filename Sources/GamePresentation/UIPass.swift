import Foundation

/// UI overlay pass. Renders the loading screen when `loadingProgress` is provided,
/// otherwise renders the Metal HUD component tree (GameUI) at layer 6.
public struct UIPass: RenderPass {
    public let loadingProgress: LoadingScreenInput?
    public let displayState: DisplayListState?
    public let worldWidth: Int
    public let worldHeight: Int

    public init(
        loadingProgress: LoadingScreenInput? = nil,
        displayState: DisplayListState? = nil,
        worldWidth: Int = 0,
        worldHeight: Int = 0
    ) {
        self.loadingProgress = loadingProgress
        self.displayState = displayState
        self.worldWidth = worldWidth
        self.worldHeight = worldHeight
    }

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let pixelCount = context.viewport.columns * context.viewport.rows

        // Loading screen path (unchanged)
        guard let progress = loadingProgress else {
            // Game UI path: render GameUI component tree to layer 6
            guard let state = displayState else {
                return LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), renderedChunks: 0, drawCalls: 0)
            }
            var gameUI = GameUI(outputHeight: context.viewport.rows)
            gameUI.addChild(HudBar())
            let list = gameUI.displayList(state: state)
            let pixels = DisplayListRaster.overlay(list)
            return LayerOutput(pixels: pixels, renderedChunks: 0, drawCalls: 1)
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
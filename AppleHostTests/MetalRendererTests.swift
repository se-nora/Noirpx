import XCTest
import MetalKit
@testable import Noirpx

/// Builds the real `MetalRenderer`, so its shader source is compiled and its
/// pipelines are created, then draws one lit cave frame offscreen. The renderer
/// reports shader, pipeline, lighting-fallback, and command-buffer failures
/// through `onError`, which must never fire.
@MainActor
final class MetalRendererTests: XCTestCase {
    func testRendererDrawsLitFrameWithoutErrors() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let gameModel = GameModel(settingsStorage: InMemorySettingsStorage())
        gameModel.newRun(seed: 42)
        let deadline = Date(timeIntervalSinceNow: 60)
        while gameModel.currentBundle?.renderFrame == nil, Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let frame = try XCTUnwrap(gameModel.currentBundle?.renderFrame, "No cave frame was published")
        XCTAssertFalse(frame.lightSources.filter { !$0.type.isAmbient }.isEmpty)

        var errors: [String] = []
        var litFrames = 0
        let renderer = MetalRenderer(
            device: device,
            onFPS: { _ in },
            onRenderedChunks: { _ in },
            onError: { errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in litFrames += 1 },
            onFrameTime: { _ in },
            onUpdate: { _ in }
        )
        renderer.setGameModel(gameModel, seed: 42)

        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 640, height: 400), device: device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 640, height: 400)
        renderer.draw(in: view)

        // Errors arrive through the main queue, command-buffer failures only
        // after the GPU finishes the frame.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(litFrames, 1, "The frame did not reach the lighting pass")
        XCTAssertEqual(errors, [])
    }
}

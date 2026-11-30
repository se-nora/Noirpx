import Foundation
import SimulationCore

/// Builds the light map from RenderFrame's lightSources.
/// Matches FixturePixels.lightMapFromRenderFrame exactly.
public struct LightingPass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let width = context.viewport.columns
        let height = context.viewport.rows
        let pixelCount = width * height

        // Use camera position for light map projection to match rasterization exactly.
        // If camera is nil, fall back to viewport center. Round to cell to match other passes.
        let cameraPosition: SIMD2<Float>
        if let camera = context.camera {
            cameraPosition = SIMD2<Float>(
                Float(camera.position.x.rounded()),
                Float(camera.position.y.rounded())
            )
        } else {
            cameraPosition = SIMD2<Float>(Float(context.viewport.center.x), Float(context.viewport.center.y))
        }

        let lightBytes = FixturePixels.lightMapFromRenderFrame(
            renderFrame: frame,
            viewport: context.viewport,
            camera: RenderCamera(
                position: cameraPosition,
                columns: width,
                rows: height,
                longEdgeCells: FixtureViewport.longEdgeCells
            )
        )

        return LayerOutput(pixels: lightBytes, renderedChunks: 0, drawCalls: frame.lightSources.count)
    }
}
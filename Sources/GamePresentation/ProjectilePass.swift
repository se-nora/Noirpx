import Foundation
import SimulationCore

/// Draws projectiles on top of materials (single pixel tinted by primary material).
/// Matches FixturePixels.rasterizeFromRenderFrame projectile loop exactly.
public struct ProjectilePass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let width = context.viewport.columns
        let height = context.viewport.rows
        let pixelCount = width * height

        // Transparent buffer; opaque pixels mark projectile locations.
        var pixels = [UInt8](repeating: 0, count: pixelCount * 4)

        let camX = context.camera.map { Int($0.position.x.rounded()) } ?? context.viewport.center.x
        let camY = context.camera.map { Int($0.position.y.rounded()) } ?? context.viewport.center.y

        for projectile in frame.projectiles {
            let cell = projectile.position.cell()
            let x = cell.x - camX + width / 2
            let y = height / 2 - 1 - cell.y + camY
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let material = RecipeRegistry.blueprintById[projectile.blueprintId]?.primaryMaterial ?? .empty
            FixturePixels.storeRGBA(FixturePixels.materialColor(material), into: &pixels, pixel: y * width + x)
        }

        return LayerOutput(pixels: pixels, renderedChunks: 0, drawCalls: frame.projectiles.count)
    }
}
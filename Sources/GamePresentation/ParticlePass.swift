import Foundation
import SimulationCore

/// Draws debris particles on top of projectiles (single pixel tinted by material).
/// Matches FixturePixels.rasterizeFromRenderFrame debris loop exactly.
public struct ParticlePass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let width = context.viewport.columns
        let height = context.viewport.rows
        let pixelCount = width * height

        var pixels = [UInt8](repeating: 0, count: pixelCount * 4)

        let camX = context.camera.map { Int($0.position.x.rounded()) } ?? context.viewport.center.x
        let camY = context.camera.map { Int($0.position.y.rounded()) } ?? context.viewport.center.y

        // Sort by ID for deterministic order-independence.
        for particle in frame.debris.sorted(by: { $0.id < $1.id }) {
            let cell = particle.cell
            let x = cell.x - camX + width / 2
            let y = height / 2 - 1 - cell.y + camY
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let color = FixturePixels.materialColor(particle.material)
            let base = y * width + x
            // Little-endian BGRA to match FixturePixels.rasterizeFromRenderFrame (color.littleEndian).
            pixels[base * 4]     = UInt8(color & 0xff)           // B
            pixels[base * 4 + 1] = UInt8((color >> 8) & 0xff)    // G
            pixels[base * 4 + 2] = UInt8((color >> 16) & 0xff)   // R
            pixels[base * 4 + 3] = UInt8((color >> 24) & 0xff)   // A
        }

        return LayerOutput(pixels: pixels, renderedChunks: 0, drawCalls: frame.debris.count)
    }
}
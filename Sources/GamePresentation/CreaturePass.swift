import Foundation
import SimulationCore

/// Draws creatures from RenderFrame.
/// Matches FixturePixels.rasterizeFromRenderFrame creature loop exactly.
public struct CreaturePass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let width = context.viewport.columns
        let height = context.viewport.rows
        let pixelCount = width * height

        var pixels = [UInt8](repeating: 0, count: pixelCount * 4)

        let camX = context.camera.map { Int($0.position.x.rounded()) } ?? context.viewport.center.x
        let camY = context.camera.map { Int($0.position.y.rounded()) } ?? context.viewport.center.y

        for creature in frame.creatures {
            let species = species(for: creature.kind)
            let w = species.width
            let h = species.height
            // Old rasterize: creature.position is lower-left, loop dy 0..<height, dx 0..<width
            // Position matches: x = creature.position.x + dx - viewport.center.x + width/2
            // y = height/2 - 1 - creature.position.y - dy + viewport.center.y
            let baseColor = FixturePixels.creatureColor(kind: creature.kind)
            // Old: brighter when attacking (creature.state == .attack)
            let color = creature.state == .attack ? FixturePixels.lighter(color: baseColor) : baseColor

            for dy in 0..<h {
                for dx in 0..<w {
                    let x = creature.position.x + dx - camX + width / 2
                    let y = height / 2 - 1 - creature.position.y - dy + camY
                    guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                    let base = y * width + x
                    // Little-endian BGRA to match FixturePixels.rasterizeFromRenderFrame (color.littleEndian).
                    pixels[base * 4]     = UInt8(color & 0xff)           // B
                    pixels[base * 4 + 1] = UInt8((color >> 8) & 0xff)    // G
                    pixels[base * 4 + 2] = UInt8((color >> 16) & 0xff)   // R
                    pixels[base * 4 + 3] = UInt8((color >> 24) & 0xff)   // A
                }
            }
            // Note: Old rasterize does NOT add hitFlash hazard marks for creatures.
        }

        return LayerOutput(pixels: pixels, renderedChunks: 0, drawCalls: frame.creatures.count)
    }
}
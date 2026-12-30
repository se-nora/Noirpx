import SimulationCore

/// Draws the boss, then the loot pickup glyphs over it: the cells that hide a
/// creature figure. Creatures are finer than a cell and have pictures of their
/// own (`CreatureFigureLayer`).
public struct BossAndPickupPass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let width = context.viewport.columns
        let height = context.viewport.rows
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        let camX = context.camera.map { Int($0.position.x.rounded()) } ?? context.viewport.center.x
        let camY = context.camera.map { Int($0.position.y.rounded()) } ?? context.viewport.center.y

        // The same cells and order as FixturePixels.rasterize.
        frame.boss?.draw(columns: width, rows: height, cameraX: camX, cameraY: camY) { pixel, color in
            FixturePixels.storeRGBA(color, into: &pixels, pixel: pixel)
        }
        for pickup in frame.pickups {
            for cell in pickup.glyph {
                let x = pickup.position.x + cell.dx - camX + width / 2
                let y = height / 2 - 1 - pickup.position.y - cell.dy + camY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                FixturePixels.storeRGBA(cell.color, into: &pixels, pixel: y * width + x)
            }
        }

        return LayerOutput(pixels: pixels, renderedChunks: 0,
                           drawCalls: (frame.boss == nil ? 0 : 1) + frame.pickups.count)
    }
}

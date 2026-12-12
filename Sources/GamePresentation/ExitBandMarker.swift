import Foundation

/// Dotted line on the cave's exit boundary row: one cell row high across the
/// visible columns, drawn after lighting and under the UI so it keeps a fixed
/// bright colour in the dark. Dashes overwrite their cells; gap cells keep the
/// scene colour underneath. The pattern scrolls with the world (dash phase is
/// keyed to world x) and steps only with the simulation tick. Presentation
/// only: it adds no light source and the simulation never reads it.
public enum ExitBandMarker {
    /// Dash colour (bright cyan), written unlit.
    public static let color: (r: UInt8, g: UInt8, b: UInt8) = (0x5c, 0xff, 0xe6)
    /// Cells per dash within one pattern period.
    public static let dashLength = 2
    /// Cells per dash-and-gap pattern period.
    public static let period = 4
    /// Simulation ticks per one-cell pattern step.
    public static let stepTicks: UInt64 = 8
    /// Alpha the Metal host writes for the dashes. Its composite's alpha is a
    /// lit flag read by the fragment shader: 255 lit, 0 (this value) drawn
    /// unlit at its own colour, no other value. `RenderGraph.composite` lights
    /// the scene before the marker and draws it with 255.
    public static let unlitAlpha: UInt8 = 0

    /// Viewport row of `boundaryRow` (world row), or nil when off-screen.
    /// Same projection as the blast flash and the chunk raster.
    public static func screenRow(boundaryRow: Int, cameraY: Int, rows: Int) -> Int? {
        let row = rows / 2 - 1 - boundaryRow + cameraY
        return (0..<rows).contains(row) ? row : nil
    }

    /// Whether the cell at `worldX` is a dash cell at `tick`.
    public static func isDash(worldX: Int, tick: UInt64) -> Bool {
        let phase = Int((tick / stepTicks) % UInt64(period))
        return ((worldX + phase) % period + period) % period < dashLength
    }

    /// Writes the dash cells of the boundary row into `rgba` (RGB = `color`,
    /// A = `alpha`) and leaves gap cells untouched. No-op when `boundaryRow`
    /// is nil or off-screen.
    public static func draw(
        into rgba: inout [UInt8],
        columns: Int,
        rows: Int,
        boundaryRow: Int?,
        tick: UInt64,
        cameraX: Int,
        cameraY: Int,
        alpha: UInt8 = 255
    ) {
        guard let boundaryRow,
              columns > 0,
              rgba.count >= columns * rows * 4,
              let row = screenRow(boundaryRow: boundaryRow, cameraY: cameraY, rows: rows) else { return }
        let worldXAtColumnZero = cameraX - columns / 2
        for column in 0..<columns where isDash(worldX: worldXAtColumnZero + column, tick: tick) {
            let index = (row * columns + column) * 4
            rgba[index] = color.r
            rgba[index + 1] = color.g
            rgba[index + 2] = color.b
            rgba[index + 3] = alpha
        }
    }
}

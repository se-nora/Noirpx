import SimulationCore

/// The witch as the camera sees her: her picture, placed on the cell grid, with
/// everything in front of her already resolved into it.
///
/// The picture is aligned to whole cells, so each of its texels belongs to one
/// cell. An opaque cell in front of her empties its texels, and the cell picture
/// shows through. A translucent one is blended onto her colour with the formula
/// the cells use, and the texel keeps its alpha, which is a class mark
/// (`WitchRasterizer`). An emptied texel stays empty until the next `draw`.
///
/// Call order is the draw order of the cells: `draw`, `hideHazardMarks`,
/// `applyDynamicLayers`, `applyFlash`, `hideExitDashes`, then `composite`.
///
/// The buffers are reused. Keep one `var`: a copy alive during the next `draw`
/// makes it allocate through copy-on-write.
public struct WitchLayer: Sendable {
    /// Added to a texel coordinate before it is floored, in texels. At some
    /// scales a pixel centre lies exactly on a texel edge; without the bias,
    /// rounding noise would choose the texel. The Metal shader uses it too.
    public static let texelBias: Float = 1.0 / 128

    private static let columnsOfCells = WitchRasterizer.width / WitchRasterizer.pixelsPerCell
    private static let rowsOfCells = WitchRasterizer.height / WitchRasterizer.pixelsPerCell

    private var rasterizer = WitchRasterizer()
    /// RGBA, row 0 on top, `WitchRasterizer.byteCount` bytes.
    public private(set) var pixels = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
    /// Grid cell of the picture's top left corner; may lie outside the grid.
    public private(set) var column = 0
    public private(set) var row = 0

    /// The view of the last `draw`; an empty grid before the first one.
    private var cameraX = 0
    private var cameraY = 0
    private var gridColumns = 0
    private var gridRows = 0

    public init() {}

    /// Replaces the picture with `witch`, seen by a camera centered on cell
    /// (`cameraX`, `cameraY`) in a grid of `columns` x `rows` cells.
    public mutating func draw(_ witch: RenderWitch, cameraX: Int, cameraY: Int, columns: Int, rows: Int) {
        precondition(columns > 0 && rows > 0)
        let origin = rasterizer.rasterize(joints: witch.joints, facing: witch.facing, isHatWorn: witch.isHatWorn,
                                          isWandHeld: witch.isWandHeld, into: &pixels)
        column = origin.x - cameraX + columns / 2
        row = rows / 2 - 1 - (origin.y + Self.rowsOfCells - 1) + cameraY
        self.cameraX = cameraX
        self.cameraY = cameraY
        gridColumns = columns
        gridRows = rows
    }

    // MARK: - What is in front of her

    /// Empties the texels of one grid cell; a cell outside the picture is ignored.
    public mutating func hide(column: Int, row: Int) {
        let cellX = column - self.column, cellY = row - self.row
        guard (0..<Self.columnsOfCells).contains(cellX), (0..<Self.rowsOfCells).contains(cellY) else { return }
        let side = WitchRasterizer.pixelsPerCell
        for y in (cellY * side)..<((cellY + 1) * side) {
            for x in (cellX * side)..<((cellX + 1) * side) {
                let texel = 4 * (y * WitchRasterizer.width + x)
                for byte in texel..<(texel + 4) { pixels[byte] = 0 }
            }
        }
    }

    /// Empties the cells that show a hazard mark for a player at `player`
    /// (lower-left cell of the box).
    public mutating func hideHazardMarks(in snapshot: SimulationSnapshot, player: CellPosition) {
        let marks = PlayerOverlay.hazardMarks(in: snapshot, player: player, cameraX: cameraX, cameraY: cameraY,
                                              columns: gridColumns, rows: gridRows)
        for mark in marks { hide(column: mark.index % gridColumns, row: mark.index / gridColumns) }
    }

    /// Resolves projectiles (layer 2), particles (3) and creatures (4) by the
    /// rules of `RenderGraph.compositeDynamicLayers`. `layers` starts at layer 0;
    /// layers missing from a shorter list hide nothing.
    public mutating func applyDynamicLayers(_ layers: [LayerOutput]) {
        for (index, layer) in layers.prefix(5).enumerated() where index >= 2 {
            precondition(layer.pixels.count >= gridColumns * gridRows * 4)
            let isParticles = index == 3
            for row in visibleRows {
                for column in visibleColumns {
                    let source = 4 * (row * gridColumns + column)
                    let alpha = layer.pixels[source + 3]
                    if alpha == 255 {
                        hide(column: column, row: row)
                    } else if isParticles && alpha > 0 {
                        blend(column: column, row: row) { channel, destination in
                            RenderGraph.sourceOver(layer.pixels[source + channel], onto: destination, alpha: alpha)
                        }
                    }
                }
            }
        }
    }

    /// Blends the blast flash onto her where `coverage` holds the cell. nil is no flash.
    public mutating func applyFlash(_ coverage: BlastFlashCoverage?) {
        guard let coverage else { return }
        precondition(coverage.columns == gridColumns && coverage.rows == gridRows)
        for row in visibleRows {
            for column in visibleColumns where coverage.contains(column: column, row: row) {
                blend(column: column, row: row) { channel, destination in
                    let flash = UInt8(truncatingIfNeeded: FixturePixels.blastFlashColor >> UInt32(8 * channel))
                    return RenderGraph.sourceOver(flash, onto: destination, alpha: coverage.alpha)
                }
            }
        }
    }

    /// Empties the cells `ExitBandMarker.draw` writes for the same boundary row and tick.
    public mutating func hideExitDashes(boundaryRow: Int?, tick: UInt64) {
        guard let boundaryRow,
              let row = ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: cameraY, rows: gridRows)
        else { return }
        for column in visibleColumns
        where ExitBandMarker.isDash(worldX: cameraX - gridColumns / 2 + column, tick: tick) {
            hide(column: column, row: row)
        }
    }

    /// The grid cells the picture covers.
    private var visibleColumns: Range<Int> {
        (column..<column + Self.columnsOfCells).clamped(to: 0..<gridColumns)
    }

    private var visibleRows: Range<Int> {
        (row..<row + Self.rowsOfCells).clamped(to: 0..<gridRows)
    }

    /// Replaces the RGB of every texel of a visible cell that is not empty by
    /// `result(channel, value)`.
    private mutating func blend(column: Int, row: Int, _ result: (Int, UInt8) -> UInt8) {
        let side = WitchRasterizer.pixelsPerCell
        let left = (column - self.column) * side, top = (row - self.row) * side
        for y in top..<(top + side) {
            for x in left..<(left + side) {
                let texel = 4 * (y * WitchRasterizer.width + x)
                guard pixels[texel + 3] != WitchRasterizer.emptyAlpha else { continue }
                for channel in 0..<3 { pixels[texel + channel] = result(channel, pixels[texel + channel]) }
            }
        }
    }

    // MARK: - Output

    /// Draws her lit over `image`, the scene after the nearest upscale from the
    /// grid to `width` x `height` RGBA pixels. `lightMap` holds one RGBA texel
    /// per grid cell and is read bilinearly, clamped to its edge, as the Metal
    /// sampler does. A glow texel gets at least `LightingPass.selfLightFloor`.
    /// Pixels where she is empty are not touched.
    public func composite(onto image: inout [UInt8], width: Int, height: Int, lightMap: [UInt8], ambient: Float) {
        guard gridColumns > 0, gridRows > 0 else { return }
        precondition(width > 0 && height > 0 && image.count >= width * height * 4)
        precondition(lightMap.count >= gridColumns * gridRows * 4 && ambient.isFinite)
        let columns = Self.pixelRange(origin: column, cells: Self.columnsOfCells, size: width, grid: gridColumns)
        for y in Self.pixelRange(origin: row, cells: Self.rowsOfCells, size: height, grid: gridRows) {
            for x in columns {
                guard let texel = texel(atX: x, y: y, width: width, height: height) else { continue }
                let alpha = pixels[4 * texel + 3]
                guard alpha != WitchRasterizer.emptyAlpha else { continue }
                let lightX = Self.lightSample(pixel: x, size: width, grid: gridColumns)
                let lightY = Self.lightSample(pixel: y, size: height, grid: gridRows)
                let pixel = 4 * (y * width + x)
                for channel in 0..<3 {
                    func light(_ column: Int, _ row: Int) -> Float {
                        Float(lightMap[4 * (row * gridColumns + column) + channel]) / 255
                    }
                    let top = light(lightX.low, lightY.low) * (1 - lightX.fraction)
                        + light(lightX.high, lightY.low) * lightX.fraction
                    let bottom = light(lightX.low, lightY.high) * (1 - lightX.fraction)
                        + light(lightX.high, lightY.high) * lightX.fraction
                    var level = top * (1 - lightY.fraction) + bottom * lightY.fraction
                    if alpha == WitchRasterizer.glowAlpha { level = max(level, LightingPass.selfLightFloor) }
                    image[pixel + channel] = FixturePixels.lit(pixels[4 * texel + channel], light: level,
                                                               ambient: ambient)
                }
                image[pixel + 3] = 255
            }
        }
    }

    /// The texel (`y * WitchRasterizer.width + x`) under the centre of an output
    /// pixel, or nil outside the picture. The texel may be empty.
    func texel(atX x: Int, y: Int, width: Int, height: Int) -> Int? {
        guard let texelX = Self.texel(pixel: x, size: width, grid: gridColumns, origin: column,
                                      count: WitchRasterizer.width),
              let texelY = Self.texel(pixel: y, size: height, grid: gridRows, origin: row,
                                      count: WitchRasterizer.height) else { return nil }
        return texelY * WitchRasterizer.width + texelX
    }

    /// Grid coordinate, along one axis, of the centre of an output pixel.
    private static func cell(pixel: Int, size: Int, grid: Int) -> Float {
        (Float(pixel) + 0.5) / Float(size) * Float(grid)
    }

    private static func texel(pixel: Int, size: Int, grid: Int, origin: Int, count: Int) -> Int? {
        let position = (cell(pixel: pixel, size: size, grid: grid) - Float(origin))
            * Float(WitchRasterizer.pixelsPerCell) + texelBias
        guard position >= 0, position < Float(count) else { return nil }
        return Int(position)
    }

    /// The output pixels whose centre can lie in the picture, along one axis.
    private static func pixelRange(origin: Int, cells: Int, size: Int, grid: Int) -> Range<Int> {
        let start = origin * size / grid - 1
        let end = (origin + cells) * size / grid + 1
        return (start..<end).clamped(to: 0..<size)
    }

    /// The two light texels around the centre of an output pixel, clamped to
    /// the edge, and the weight of the second.
    private static func lightSample(pixel: Int, size: Int, grid: Int) -> (low: Int, high: Int, fraction: Float) {
        let position = cell(pixel: pixel, size: size, grid: grid) - 0.5
        let low = position.rounded(.down)
        let index = Int(low)
        return (max(index, 0), min(index + 1, grid - 1), position - low)
    }
}

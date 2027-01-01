import SimulationCore

/// One `FigureCanvas` picture on the cell grid. `WitchLayer` and
/// `CreatureFigureLayer` document the rules its methods follow.
struct FigurePicture: Sendable {
    /// The cells of a creature's picture. The witch's covers more.
    static let columnsOfCells = FigureCanvas.width / FigureCanvas.pixelsPerCell
    static let rowsOfCells = FigureCanvas.height / FigureCanvas.pixelsPerCell

    /// Texels per side.
    let side: Int
    var pixels: [UInt8]
    private(set) var column = 0
    private(set) var row = 0
    /// Empty before the first `place`.
    private(set) var gridColumns = 0
    private(set) var gridRows = 0

    private var cellsPerSide: Int { side / FigureCanvas.pixelsPerCell }

    init(side: Int = FigureCanvas.width) {
        self.side = side
        pixels = [UInt8](repeating: 0, count: side * side * 4)
    }

    /// Puts the picture whose lower left world cell is `origin` on the grid.
    mutating func place(at origin: CellPosition, cameraX: Int, cameraY: Int, columns: Int, rows: Int) {
        column = origin.x - cameraX + columns / 2
        row = rows / 2 - 1 - (origin.y + cellsPerSide - 1) + cameraY
        gridColumns = columns
        gridRows = rows
    }

    /// Whether every texel is empty.
    var isEmpty: Bool {
        var alpha = 3
        while alpha < pixels.count {
            if pixels[alpha] != FigureCanvas.emptyAlpha { return false }
            alpha += 4
        }
        return true
    }

    /// Empties the outermost cells on all four sides.
    mutating func clearMargin() {
        let margin = FigureCanvas.pixelsPerCell
        for y in 0..<side {
            let isMarginRow = y < margin || y >= side - margin
            clear(row: y, columns: 0..<(isMarginRow ? side : margin))
            if !isMarginRow { clear(row: y, columns: (side - margin)..<side) }
        }
    }

    private mutating func clear(row: Int, columns: Range<Int>) {
        let start = 4 * row * side
        for byte in (start + 4 * columns.lowerBound)..<(start + 4 * columns.upperBound) { pixels[byte] = 0 }
    }

    // MARK: - What is in front of it

    mutating func hide(column: Int, row: Int) {
        let cellX = column - self.column, cellY = row - self.row
        guard (0..<cellsPerSide).contains(cellX), (0..<cellsPerSide).contains(cellY) else { return }
        let scale = FigureCanvas.pixelsPerCell
        for y in (cellY * scale)..<((cellY + 1) * scale) {
            clear(row: y, columns: (cellX * scale)..<((cellX + 1) * scale))
        }
    }

    mutating func applyDynamicLayers(_ layers: [LayerOutput]) {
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

    mutating func applyFlash(_ coverage: BlastFlashCoverage) {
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

    /// Empties the cells of grid row `row` in which `ExitBandMarker` draws a dash,
    /// for a grid whose first column is world column `leftWorldX`.
    mutating func hideExitDashes(row: Int, leftWorldX: Int, tick: UInt64) {
        for column in visibleColumns where ExitBandMarker.isDash(worldX: leftWorldX + column, tick: tick) {
            hide(column: column, row: row)
        }
    }

    /// Empties the cells that `layer` covers completely. A translucent cell
    /// changes nothing.
    mutating func hideOpaqueCells(of layer: LayerOutput) {
        precondition(layer.pixels.count >= gridColumns * gridRows * 4)
        for row in visibleRows {
            for column in visibleColumns where layer.pixels[4 * (row * gridColumns + column) + 3] == 255 {
                hide(column: column, row: row)
            }
        }
    }

    /// The grid cells the picture covers; empty when it lies outside the grid.
    private var visibleColumns: Range<Int> {
        (column..<column + cellsPerSide).clamped(to: 0..<gridColumns)
    }

    private var visibleRows: Range<Int> {
        (row..<row + cellsPerSide).clamped(to: 0..<gridRows)
    }

    /// Replaces the RGB of every texel of a visible cell that is not empty by
    /// `result(channel, value)`.
    private mutating func blend(column: Int, row: Int, _ result: (Int, UInt8) -> UInt8) {
        let scale = FigureCanvas.pixelsPerCell
        let left = (column - self.column) * scale, top = (row - self.row) * scale
        for y in top..<(top + scale) {
            for x in left..<(left + scale) {
                let texel = 4 * (y * side + x)
                guard pixels[texel + 3] != FigureCanvas.emptyAlpha else { continue }
                for channel in 0..<3 { pixels[texel + channel] = result(channel, pixels[texel + channel]) }
            }
        }
    }

    // MARK: - Output

    func composite(onto image: inout [UInt8], width: Int, height: Int, lightMap: [UInt8], ambient: Float) {
        guard gridColumns > 0, gridRows > 0 else { return }
        precondition(width > 0 && height > 0 && image.count >= width * height * 4)
        precondition(lightMap.count >= gridColumns * gridRows * 4 && ambient.isFinite)
        let columns = Self.pixelRange(origin: column, cells: cellsPerSide, size: width, grid: gridColumns)
        for y in Self.pixelRange(origin: row, cells: cellsPerSide, size: height, grid: gridRows) {
            for x in columns {
                guard let texel = texel(atX: x, y: y, width: width, height: height) else { continue }
                let alpha = pixels[4 * texel + 3]
                guard alpha != FigureCanvas.emptyAlpha else { continue }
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
                    if alpha == FigureCanvas.glowAlpha { level = max(level, LightingPass.selfLightFloor) }
                    image[pixel + channel] = FixturePixels.lit(pixels[4 * texel + channel], light: level,
                                                               ambient: ambient)
                }
                image[pixel + 3] = 255
            }
        }
    }

    func texel(atX x: Int, y: Int, width: Int, height: Int) -> Int? {
        guard let texelX = Self.texel(pixel: x, size: width, grid: gridColumns, origin: column,
                                      count: side),
              let texelY = Self.texel(pixel: y, size: height, grid: gridRows, origin: row,
                                      count: side) else { return nil }
        return texelY * side + texelX
    }

    /// Grid coordinate, along one axis, of the centre of an output pixel.
    private static func cell(pixel: Int, size: Int, grid: Int) -> Float {
        (Float(pixel) + 0.5) / Float(size) * Float(grid)
    }

    private static func texel(pixel: Int, size: Int, grid: Int, origin: Int, count: Int) -> Int? {
        let position = (cell(pixel: pixel, size: size, grid: grid) - Float(origin))
            * Float(FigureCanvas.pixelsPerCell) + WitchLayer.texelBias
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

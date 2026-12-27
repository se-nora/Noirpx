import SimulationCore

/// The witch as the camera sees her: her picture, and a second one for a hat that
/// is off her head, each placed on the cell grid with everything in front of it
/// already resolved into it.
///
/// A picture is aligned to whole cells, so each of its texels belongs to one
/// cell. An opaque cell in front of it empties its texels, and the cell picture
/// shows through. A translucent one is blended onto its colour with the formula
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

    private var rasterizer = WitchRasterizer()
    private var witch = WitchPicture()
    private var hat = WitchPicture()

    /// Whether the last `draw` had a hat off her head. Otherwise the `hat...`
    /// members mean nothing, and no call changes or shows that picture.
    public private(set) var isHatDrawn = false

    /// The camera of the last `draw`.
    private var cameraX = 0
    private var cameraY = 0

    public init() {}

    /// Her picture: RGBA, row 0 on top, `WitchRasterizer.byteCount` bytes.
    public var pixels: [UInt8] { witch.pixels }
    /// Grid cell of her picture's top left corner; may lie outside the grid.
    public var column: Int { witch.column }
    public var row: Int { witch.row }

    /// The same for the hat's picture.
    public var hatPixels: [UInt8] { hat.pixels }
    public var hatColumn: Int { hat.column }
    public var hatRow: Int { hat.row }

    /// Replaces the pictures with `witch`, seen by a camera centered on cell
    /// (`cameraX`, `cameraY`) in a grid of `columns` x `rows` cells.
    public mutating func draw(_ witch: RenderWitch, cameraX: Int, cameraY: Int, columns: Int, rows: Int) {
        precondition(columns > 0 && rows > 0)
        self.cameraX = cameraX
        self.cameraY = cameraY
        let origin = rasterizer.rasterize(joints: witch.joints, facing: witch.facing, isHatWorn: witch.isHatWorn,
                                          isWandHeld: witch.isWandHeld, into: &self.witch.pixels)
        self.witch.place(at: origin, cameraX: cameraX, cameraY: cameraY, columns: columns, rows: rows)

        isHatDrawn = witch.freeHat != nil
        guard let freeHat = witch.freeHat else { return }
        let hatOrigin = rasterizer.rasterizeHat(joints: freeHat.joints, facing: freeHat.facing, into: &hat.pixels)
        hat.place(at: hatOrigin, cameraX: cameraX, cameraY: cameraY, columns: columns, rows: rows)
    }

    // MARK: - What is in front of her

    /// Empties the texels of one grid cell; a cell outside a picture is ignored.
    public mutating func hide(column: Int, row: Int) {
        updatePictures { $0.hide(column: column, row: row) }
    }

    /// Empties the cells that show a hazard mark for a player at `player`
    /// (lower-left cell of the box).
    public mutating func hideHazardMarks(in snapshot: SimulationSnapshot, player: CellPosition) {
        let columns = witch.gridColumns
        let marks = PlayerOverlay.hazardMarks(in: snapshot, player: player, cameraX: cameraX, cameraY: cameraY,
                                              columns: columns, rows: witch.gridRows)
        for mark in marks { hide(column: mark.index % columns, row: mark.index / columns) }
    }

    /// Resolves projectiles (layer 2), particles (3) and creatures (4) by the
    /// rules of `RenderGraph.compositeDynamicLayers`. `layers` starts at layer 0;
    /// layers missing from a shorter list hide nothing.
    public mutating func applyDynamicLayers(_ layers: [LayerOutput]) {
        updatePictures { $0.applyDynamicLayers(layers) }
    }

    /// Blends the blast flash onto her where `coverage` holds the cell. nil is no flash.
    public mutating func applyFlash(_ coverage: BlastFlashCoverage?) {
        guard let coverage else { return }
        updatePictures { $0.applyFlash(coverage) }
    }

    /// Empties the cells `ExitBandMarker.draw` writes for the same boundary row and tick.
    public mutating func hideExitDashes(boundaryRow: Int?, tick: UInt64) {
        guard let boundaryRow,
              let row = ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: cameraY, rows: witch.gridRows)
        else { return }
        let leftWorldX = cameraX - witch.gridColumns / 2
        updatePictures { picture in
            for column in picture.visibleColumns
            where ExitBandMarker.isDash(worldX: leftWorldX + column, tick: tick) {
                picture.hide(column: column, row: row)
            }
        }
    }

    private mutating func updatePictures(_ update: (inout WitchPicture) -> Void) {
        update(&witch)
        if isHatDrawn { update(&hat) }
    }

    // MARK: - Output

    /// Draws her, then the hat over her, lit over `image`, the scene after the
    /// nearest upscale from the grid to `width` x `height` RGBA pixels. `lightMap`
    /// holds one RGBA texel per grid cell and is read bilinearly, clamped to its
    /// edge, as the Metal sampler does. A glow texel gets at least
    /// `LightingPass.selfLightFloor`. Pixels where both are empty are not touched.
    public func composite(onto image: inout [UInt8], width: Int, height: Int, lightMap: [UInt8], ambient: Float) {
        witch.composite(onto: &image, width: width, height: height, lightMap: lightMap, ambient: ambient)
        if isHatDrawn {
            hat.composite(onto: &image, width: width, height: height, lightMap: lightMap, ambient: ambient)
        }
    }

    /// The texel (`y * WitchRasterizer.width + x`) of her picture under the centre
    /// of an output pixel, or nil outside the picture. The texel may be empty.
    func texel(atX x: Int, y: Int, width: Int, height: Int) -> Int? {
        witch.texel(atX: x, y: y, width: width, height: height)
    }

    /// `texel` for the hat's picture; nil while no hat is drawn.
    func hatTexel(atX x: Int, y: Int, width: Int, height: Int) -> Int? {
        isHatDrawn ? hat.texel(atX: x, y: y, width: width, height: height) : nil
    }
}

/// One `WitchRasterizer` picture on the cell grid. `WitchLayer` documents the
/// rules its methods follow.
struct WitchPicture: Sendable {
    private static let columnsOfCells = WitchRasterizer.width / WitchRasterizer.pixelsPerCell
    private static let rowsOfCells = WitchRasterizer.height / WitchRasterizer.pixelsPerCell

    var pixels = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
    private(set) var column = 0
    private(set) var row = 0
    /// Empty before the first `place`.
    private(set) var gridColumns = 0
    private(set) var gridRows = 0

    /// Puts the picture whose lower left world cell is `origin` on the grid.
    mutating func place(at origin: CellPosition, cameraX: Int, cameraY: Int, columns: Int, rows: Int) {
        column = origin.x - cameraX + columns / 2
        row = rows / 2 - 1 - (origin.y + Self.rowsOfCells - 1) + cameraY
        gridColumns = columns
        gridRows = rows
    }

    // MARK: - What is in front of it

    mutating func hide(column: Int, row: Int) {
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

    /// The grid cells the picture covers; empty when it lies outside the grid.
    var visibleColumns: Range<Int> {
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

    func composite(onto image: inout [UInt8], width: Int, height: Int, lightMap: [UInt8], ambient: Float) {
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
            * Float(WitchRasterizer.pixelsPerCell) + WitchLayer.texelBias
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

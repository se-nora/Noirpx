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
/// `applyDynamicLayers`, `applyFlash`, `hideExitDashes`, `hideOpaqueCells`, then
/// `composite`.
///
/// The buffers are reused. Keep one `var`: a copy alive during the next `draw`
/// makes it allocate through copy-on-write.
public struct WitchLayer: Sendable {
    /// Added to a texel coordinate before it is floored, in texels. At some
    /// scales a pixel centre lies exactly on a texel edge; without the bias,
    /// rounding noise would choose the texel. The Metal shader uses it too.
    public static let texelBias: Float = 1.0 / 128

    private var rasterizer = WitchRasterizer()
    private var witch = FigurePicture(side: WitchRasterizer.width)
    private var hat = FigurePicture(side: WitchRasterizer.width)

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

    /// Resolves projectiles (layer 2), particles (3), boss and pickups (4) by the
    /// rules of `RenderGraph.compositeDynamicLayers`. `layers` starts at layer 0;
    /// layers missing from a shorter list hide nothing. Creatures are figures of
    /// their own, drawn over her (`CreatureFigureLayer`).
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
        updatePictures { $0.hideExitDashes(row: row, leftWorldX: leftWorldX, tick: tick) }
    }

    /// Empties the cells that `layer`, the UI, covers completely.
    mutating func hideOpaqueCells(of layer: LayerOutput) {
        updatePictures { $0.hideOpaqueCells(of: layer) }
    }

    private mutating func updatePictures(_ update: (inout FigurePicture) -> Void) {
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

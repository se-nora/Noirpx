import SimulationCore

/// The creatures as the camera sees them: pictures of 16 by 16 cells, each placed
/// on the cell grid with everything in front of it already resolved into it, by
/// the rules of `WitchLayer`.
///
/// The visible cells that a figure can reach are cut into tiles of 14 by 14 cells.
/// Each tile gets a window with a margin of one cell, in which the outline finds
/// its neighbours. The margin is emptied after drawing, so every pixel of a figure
/// is in one window, whichever way the tiles fall. A tile without a painted pixel
/// gets no window.
///
/// A slot is an index into `windows`. Slots follow ascending creature id, so a
/// later one is drawn over an earlier one.
///
/// Call order is the draw order of the cells: `draw`, `hideOpaqueCells` of the
/// boss and pickups (or `hide` for each of their cells), `applyFlash`,
/// `hideExitDashes`, `hideOpaqueCells` of the UI, then `composite`. Projectiles
/// and particles are behind the figures and must not be applied.
///
/// The buffers are reused. Keep one `var`: a copy of the layer or of a slot's
/// pixels alive during the next `draw` makes it allocate through copy-on-write.
public struct CreatureFigureLayer: Sendable {
    /// Grid cell of a picture's top left corner; may lie outside the grid.
    public struct Window: Sendable {
        public let column, row: Int
    }

    public static let maximumWindowCount = 1024
    /// Pixels on each side of a slot's picture.
    public static let pictureSide = FigureCanvas.width

    /// The windows of the last `draw`, one per used slot.
    public private(set) var windows: [Window] = []
    /// How many windows the last `draw` left out because every slot was used.
    public private(set) var droppedCount = 0

    private var rasterizer = CreatureFigureRasterizer()
    /// The pictures of the used slots, then unused ones. Never shrinks.
    private var pool: [FigurePicture] = []
    /// Scratch: indices of the creatures by ascending id.
    private var order: [Int] = []

    /// The camera and grid of the last `draw`.
    private var cameraX = 0
    private var cameraY = 0
    private var gridColumns = 0
    private var gridRows = 0

    public init() {}

    /// Replaces the pictures with `creatures`, in any order, seen by a camera
    /// centered on cell (`cameraX`, `cameraY`) in a grid of `columns` x `rows` cells.
    public mutating func draw(_ creatures: [RenderCreature], cameraX: Int, cameraY: Int, columns: Int, rows: Int) {
        precondition(columns > 0 && rows > 0)
        self.cameraX = cameraX
        self.cameraY = cameraY
        gridColumns = columns
        gridRows = rows
        windows.removeAll(keepingCapacity: true)
        droppedCount = 0

        let left = cameraX - columns / 2, top = rows / 2 - 1 + cameraY
        let view = CellRect(minX: left, minY: top - rows + 1, maxX: left + columns - 1, maxY: top)
        sort(creatures)
        for index in order { draw(creatures[index], in: view) }
    }

    /// Fills `order` by insertion: `Array.sort` can allocate, and frames publish
    /// creatures nearly in order.
    private mutating func sort(_ creatures: [RenderCreature]) {
        order.removeAll(keepingCapacity: true)
        for index in creatures.indices {
            order.append(index)
            var place = index
            while place > 0, creatures[order[place - 1]].id > creatures[index].id {
                order[place] = order[place - 1]
                place -= 1
            }
            order[place] = index
        }
    }

    private mutating func draw(_ creature: RenderCreature, in view: CellRect) {
        let reach = CreatureFigurePlan.plan(for: creature.kind).cells(around: creature.joints)
        let minX = max(reach.minX, view.minX), maxX = min(reach.maxX, view.maxX)
        let maxY = min(reach.maxY, view.maxY)
        var y = max(reach.minY, view.minY)
        while y <= maxY {
            var x = minX
            while x <= maxX {
                drawWindow(creature, tile: CellPosition(x: x, y: y))
                x += FigurePicture.columnsOfCells - 2
            }
            y += FigurePicture.rowsOfCells - 2
        }
    }

    /// Draws the tile whose lower left cell is `tile` into the next slot, and uses
    /// the slot if anything is painted.
    private mutating func drawWindow(_ creature: RenderCreature, tile: CellPosition) {
        let slot = windows.count
        if slot == pool.count { pool.append(FigurePicture()) }
        let origin = CellPosition(x: tile.x - 1, y: tile.y - 1)
        rasterizer.rasterize(creature, origin: origin, into: &pool[slot].pixels)
        pool[slot].clearMargin()
        guard !pool[slot].isEmpty else { return }
        guard slot < Self.maximumWindowCount else {
            droppedCount += 1
            return
        }
        pool[slot].place(at: origin, cameraX: cameraX, cameraY: cameraY, columns: gridColumns, rows: gridRows)
        windows.append(Window(column: pool[slot].column, row: pool[slot].row))
    }

    // MARK: - What is in front of them

    /// Empties the cells that `layer` covers completely.
    public mutating func hideOpaqueCells(of layer: LayerOutput) {
        for slot in windows.indices { pool[slot].hideOpaqueCells(of: layer) }
    }

    /// Empties the texels of one grid cell; a cell outside every picture is ignored.
    mutating func hide(column: Int, row: Int) {
        for slot in windows.indices { pool[slot].hide(column: column, row: row) }
    }

    /// Blends the blast flash onto them where `coverage` holds the cell. nil is no flash.
    public mutating func applyFlash(_ coverage: BlastFlashCoverage?) {
        guard let coverage else { return }
        for slot in windows.indices { pool[slot].applyFlash(coverage) }
    }

    /// Empties the cells `ExitBandMarker.draw` writes for the same boundary row and tick.
    public mutating func hideExitDashes(boundaryRow: Int?, tick: UInt64) {
        guard let boundaryRow,
              let row = ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: cameraY, rows: gridRows)
        else { return }
        let leftWorldX = cameraX - gridColumns / 2
        for slot in windows.indices { pool[slot].hideExitDashes(row: row, leftWorldX: leftWorldX, tick: tick) }
    }

    // MARK: - Output

    /// The picture of a used slot: RGBA, row 0 on top, 64 by 64 pixels. Alpha is
    /// the class mark of `FigureCanvas`, not opacity.
    public func pixels(slot: Int) -> [UInt8] {
        precondition(windows.indices.contains(slot))
        return pool[slot].pixels
    }

    /// Draws them lit over `image` in slot order, as `WitchLayer.composite` does.
    public func composite(onto image: inout [UInt8], width: Int, height: Int, lightMap: [UInt8], ambient: Float) {
        for slot in windows.indices {
            pool[slot].composite(onto: &image, width: width, height: height, lightMap: lightMap, ambient: ambient)
        }
    }
}

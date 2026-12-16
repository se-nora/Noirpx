import SimulationCore

/// Where the pointer sits on the world in one rendered frame, in the cell grid
/// and HUD canvas of that frame.
public struct BrushPointerSample: Equatable, Sendable {
    /// Cell under the pointer in this frame.
    public var pointerCell: CellPosition
    /// Pointer position in HUD canvas pixels.
    public var canvasX: Int
    public var canvasY: Int
    /// Center and grid of this frame's `FixtureViewport`.
    public var viewCenter: CellPosition
    public var columns: Int
    public var rows: Int

    public init(pointerCell: CellPosition, canvasX: Int, canvasY: Int,
                viewCenter: CellPosition, columns: Int, rows: Int) {
        self.pointerCell = pointerCell
        self.canvasX = canvasX
        self.canvasY = canvasY
        self.viewCenter = viewCenter
        self.columns = columns
        self.rows = rows
    }
}

/// What the brush outline is drawn from: the pointer sample and the paint hold.
public struct BrushPointer: Equatable, Sendable {
    public var sample: BrushPointerSample
    public var paintHeld: Bool
    /// Cell the held paint lands on.
    public var paintCell: CellPosition?
    /// The outline follows the pointer while not painting (a mouse, not touch).
    public var hoverPreview: Bool

    public init(_ sample: BrushPointerSample, paintHeld: Bool, paintCell: CellPosition?, hoverPreview: Bool) {
        self.sample = sample
        self.paintHeld = paintHeld
        self.paintCell = paintCell
        self.hoverPreview = hoverPreview
    }
}

/// The outline of the `BrushShape` footprint around the cell the brush paints,
/// as HUD display items.
public enum BrushOutline {
    /// Dark companion of every outline pixel, so ground of the tint's colour
    /// does not hide the outline.
    public static let edgeColor: DisplayColor = .rgba(0, 0, 0, 170)

    public static func tint(selectedMaterial: Material, explosion: Bool) -> DisplayColor {
        if explosion { return .rgba(255, 90, 30, 255) }
        if selectedMaterial == .empty { return .rgba(255, 255, 255, 200) }
        return .material(selectedMaterial)
    }

    /// The pointer at view point (`viewX`, `viewY`), mapped with the viewport
    /// this frame draws; nil outside the viewport or the world.
    public static func sample(viewX: Double, viewY: Double, viewWidth: Double, viewHeight: Double,
                              drawableWidth: Double, drawableHeight: Double, viewport: FixtureViewport,
                              worldBounds: FixtureViewport.CellRange?,
                              canvasWidth: Int, canvasHeight: Int) -> BrushPointerSample? {
        guard let cell = InputViewport.cell(viewport: viewport, worldBounds: worldBounds,
                                            viewX: viewX, viewY: viewY,
                                            viewWidth: viewWidth, viewHeight: viewHeight,
                                            drawableWidth: drawableWidth, drawableHeight: drawableHeight)
        else { return nil }
        let localX = viewX / viewWidth * drawableWidth - viewport.x
        let localY = viewY / viewHeight * drawableHeight - viewport.y
        return BrushPointerSample(
            pointerCell: cell,
            canvasX: max(0, min(canvasWidth - 1, Int(localX * Double(canvasWidth) / viewport.width))),
            canvasY: max(0, min(canvasHeight - 1, Int(localY * Double(canvasHeight) / viewport.height))),
            viewCenter: viewport.center, columns: viewport.columns, rows: viewport.rows
        )
    }

    /// Canvas pixels of the column of `cellX`, at least one wide; not clipped
    /// to the canvas.
    public static func canvasSpanX(cellX: Int, viewCenter: CellPosition, columns: Int, width: Int) -> Range<Int> {
        span(cellX - viewCenter.x + columns / 2, cells: columns, length: width)
    }

    /// Canvas pixels of the row of `cellY` (row 0 is the top), at least one
    /// high; not clipped to the canvas.
    public static func canvasSpanY(cellY: Int, viewCenter: CellPosition, rows: Int, height: Int) -> Range<Int> {
        span(viewCenter.y + rows / 2 - 1 - cellY, cells: rows, length: height)
    }

    /// One-pixel `tint` lines along the boundary of the footprint of `radius`
    /// around `center`, over the same lines widened by a pixel in `edgeColor`,
    /// clipped to the `width` × `height` canvas.
    public static func items(center: CellPosition, radius: Int, tint: DisplayColor,
                             viewCenter: CellPosition, columns: Int, rows: Int,
                             width: Int, height: Int) -> [DisplayItem] {
        // Only the rows the view shows: the footprint may be far taller.
        let topOffset = viewCenter.y + rows / 2 - 1 - center.y
        let lowest = max(1 - radius, topOffset - rows + 1)
        let highest = min(radius - 1, topOffset)
        guard lowest <= highest else { return [] }

        var lines: [DisplayRect] = []
        func column(_ cellX: Int) -> Range<Int> {
            canvasSpanX(cellX: cellX, viewCenter: viewCenter, columns: columns, width: width)
        }
        for dy in lowest...highest {
            guard let half = BrushShape.halfWidth(radius: radius, dy: dy) else { continue }
            let y = canvasSpanY(cellY: center.y + dy, viewCenter: viewCenter, rows: rows, height: height)
            let first = center.x - half
            let last = center.x + half
            lines.append(DisplayRect(x: column(first).lowerBound, y: y.lowerBound, width: 1, height: y.count))
            lines.append(DisplayRect(x: column(last).upperBound - 1, y: y.lowerBound, width: 1, height: y.count))
            // The top and bottom edges cover the cells the neighbouring row
            // does not reach.
            for (neighbor, edgeY) in [(dy + 1, y.lowerBound), (dy - 1, y.upperBound - 1)] {
                func line(_ from: Int, _ to: Int) {
                    let x = column(from).lowerBound
                    lines.append(DisplayRect(x: x, y: edgeY, width: column(to).upperBound - x, height: 1))
                }
                if let neighborHalf = BrushShape.halfWidth(radius: radius, dy: neighbor) {
                    if neighborHalf < half {
                        line(first, center.x - neighborHalf - 1)
                        line(center.x + neighborHalf + 1, last)
                    }
                } else {
                    line(first, last)
                }
            }
        }

        func fill(_ rect: DisplayRect, grownBy margin: Int, _ color: DisplayColor) -> DisplayItem? {
            let minX = max(0, rect.x - margin)
            let minY = max(0, rect.y - margin)
            let maxX = min(width, rect.x + rect.width + margin)
            let maxY = min(height, rect.y + rect.height + margin)
            guard minX < maxX, minY < maxY else { return nil }
            return .fillRect(rect: DisplayRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY),
                             color: color)
        }
        return lines.compactMap { fill($0, grownBy: 1, edgeColor) } + lines.compactMap { fill($0, grownBy: 0, tint) }
    }

    /// The cell the outline is drawn around: the held paint cell while
    /// painting, else the hovered cell where there is a hover.
    static func center(paintHeld: Bool, paintCell: CellPosition?, pointerCell: CellPosition?,
                       hoverPreview: Bool) -> CellPosition? {
        if paintHeld { return paintCell }
        return hoverPreview ? pointerCell : nil
    }

    /// The outline belongs to a run being played with the world in view.
    static func isVisible(_ state: DisplayListState) -> Bool {
        state.brushPointer != nil && !state.titleScreen && !state.settingsOpen && !state.seedEntryOpen
            && state.slotPicker == nil && state.sandboxList == nil && state.sandboxPlayback == nil
            && !state.pauseOpen && !state.runEnded && !state.worldMapOpen
    }

    private static func span(_ index: Int, cells: Int, length: Int) -> Range<Int> {
        func floorDivided(_ value: Int) -> Int {
            value >= 0 ? value / cells : -((cells - 1 - value) / cells)
        }
        let lower = floorDivided(index * length)
        return lower..<max(lower + 1, floorDivided((index + 1) * length))
    }
}

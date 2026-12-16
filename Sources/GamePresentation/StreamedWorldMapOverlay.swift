import SimulationCore

/// What the streamed map shows: the blocks around the character at a fixed
/// scale, or the whole world.
public enum StreamedWorldMapView: String, CaseIterable, Sendable {
    case local, world
}

/// Pure function building the full-canvas overlay of a streamed run's
/// explored map (`StreamedWorldMap`): fog over unexplored blocks, one fill per
/// horizontal run of explored drawn cells, a legend, a view toggle, and spawn
/// and character markers.
///
/// The local view draws one block per drawn cell of a whole number of canvas
/// pixels (`localScales`), in a window of at most `maxLocalColumns` x
/// `maxLocalRows` blocks centred on the character. In the world view each
/// drawn cell covers `step` x `step` map blocks, `step` at least
/// `minimumStep`. Both limits keep the worst case (every other drawn cell
/// explored) within the draw budget at any canvas size. A drawn cell is
/// explored when any block in it is.
public enum StreamedWorldMapOverlay {
    static let padding = 16
    /// Smallest world-view `step`: rows * ceil(columns / 2) runs stay under the budget.
    static let minimumStep = 6
    /// Canvas pixels per block in the local view, preferred first.
    static let localScales = [4, 3, 2, 1]
    /// Smallest local window worth showing.
    static let minimumLocalColumns = 32
    static let minimumLocalRows = 60
    /// Largest local window: keeps its worst case under the draw budget.
    static let maxLocalColumns = 256
    static let maxLocalRows = 192
    /// Space beside the toggle's widest label.
    static let togglePadding = 6
    static let legendGap = 12
    static let legendRowHeight = 14
    static let legendSwatchSide = 8
    static let legendTextOffset = 12
    static let markerSide = 5
    static let borderWidth = 2

    static let backdropColor = DisplayColor.rgba(10, 10, 20, 245)
    static let borderColor = DisplayColor.rgba(160, 160, 160, 255)
    static let fogColor = DisplayColor.rgba(5, 5, 10, 255)
    static let exploredColor = DisplayColor.rgba(200, 180, 120, 255)
    static let spawnColor = DisplayColor.rgba(255, 165, 0, 255)
    static let characterColor = DisplayColor.rgba(0, 255, 128, 255)
    static let characterOutlineColor = DisplayColor.black
    static let toggleFillColor = DisplayColor.rgba(0, 0, 0, 190)
    static let toggleStrokeColor = DisplayColor.rgba(160, 160, 160, 255)

    /// Everything the streamed map draws, in legend order.
    static let legendEntries: [(label: String, color: DisplayColor)] = [
        ("Explored", exploredColor),
        ("Spawn", spawnColor),
        ("You", characterColor),
    ]
    static let legendWidth = legendTextOffset + (legendEntries.map { BitmapFont.textWidth($0.label) }.max() ?? 0)
    static let legendHeight = legendEntries.count * legendRowHeight

    /// Map geometry inside a fit rect.
    struct Layout: Equatable {
        /// Map blocks per drawn cell edge.
        let step: Int
        /// Canvas pixels per drawn cell edge.
        let cell: Int
        let columns: Int
        let rows: Int
        /// Block at the map rect's top-left; 0, 0 in the world view.
        let originColumn: Int
        let originRow: Int
        let mapRect: DisplayRect
        /// Top-left of the legend's first row.
        let legendOrigin: ComponentPoint
        /// The view toggle, nil when this layout has none.
        let toggleRect: DisplayRect?

        /// Canvas rect of drawn cell (`column`, `row`).
        func cellRect(column: Int, row: Int) -> DisplayRect {
            DisplayRect(x: mapRect.x + column * cell, y: mapRect.y + row * cell, width: cell, height: cell)
        }

        /// The drawn cell holding a map block, nil when the block is outside
        /// the drawn window.
        func drawnCell(blockColumn: Int, blockRow: Int) -> (column: Int, row: Int)? {
            guard blockColumn >= originColumn, blockRow >= originRow else { return nil }
            let column = (blockColumn - originColumn) / step
            let row = (blockRow - originRow) / step
            guard column < columns, row < rows else { return nil }
            return (column, row)
        }
    }

    /// Drawn cells of the map: `step` blocks and `cell` pixels per edge.
    private typealias Grid = (step: Int, cell: Int, columns: Int, rows: Int)

    /// The overlay for `map`. The backdrop covers `screenRect`; the map,
    /// legend and toggle fit inside `fitRect` (default `screenRect`), so a
    /// caller can keep them clear of controls drawn above the map. The local
    /// view centres on `character`, or on the spawn without one. `toggleSide`
    /// is the toggle's height and least width, nil for no toggle. The toggle is
    /// drawn only when both views fit with it; without it `view` is ignored and
    /// the local view is drawn if it fits, else the world view.
    public static func makeItems(map: StreamedWorldMap, screenRect: DisplayRect,
                                 character: CellPosition?, view: StreamedWorldMapView, toggleSide: Int?,
                                 fitRect: DisplayRect? = nil) -> [DisplayItem] {
        var items: [DisplayItem] = [.fillRect(rect: screenRect, color: backdropColor)]
        let fit = fitRect ?? screenRect
        let center = character ?? map.spawn
        func fitted(_ view: StreamedWorldMapView, toggleSide: Int?) -> Layout? {
            layout(view: view, fitRect: fit, center: center, toggleSide: toggleSide)
        }
        // A view with no way back would strand the player.
        let offersToggle = toggleSide != nil
            && StreamedWorldMapView.allCases.allSatisfy { fitted($0, toggleSide: toggleSide) != nil }
        guard let layout = offersToggle
                ? fitted(view, toggleSide: toggleSide)
                : fitted(.local, toggleSide: nil) ?? fitted(.world, toggleSide: nil) else { return items }
        let mapRect = layout.mapRect

        items.append(.strokeRect(rect: DisplayRect(x: mapRect.x - borderWidth, y: mapRect.y - borderWidth,
                                                   width: mapRect.width + 2 * borderWidth,
                                                   height: mapRect.height + 2 * borderWidth),
                                 color: borderColor, lineWidth: borderWidth))
        items.append(.fillRect(rect: mapRect, color: fogColor))
        appendExploredRuns(map: map, layout: layout, into: &items)

        var legendY = layout.legendOrigin.y
        for entry in legendEntries {
            items.append(.fillRect(rect: DisplayRect(x: layout.legendOrigin.x,
                                                     y: legendY + (BitmapFont.glyphHeight - legendSwatchSide) / 2,
                                                     width: legendSwatchSide, height: legendSwatchSide),
                                   color: entry.color))
            items.append(.text(rect: DisplayRect(x: layout.legendOrigin.x + legendTextOffset, y: legendY,
                                                  width: BitmapFont.textWidth(entry.label),
                                                  height: BitmapFont.glyphHeight),
                               runs: [DisplayTextRun(text: entry.label, color: .white)],
                               baselineFromTop: BitmapFont.centeredBaseline(inHeight: BitmapFont.glyphHeight)))
            legendY += legendRowHeight
        }

        if let toggle = layout.toggleRect {
            appendToggle(rect: toggle, drawnView: view, into: &items)
        }

        if let spawn = markerRect(for: map.spawn, side: markerSide, layout: layout) {
            items.append(.fillRect(rect: spawn, color: spawnColor))
        }
        if let character, let marker = markerRect(for: character, side: markerSide, layout: layout) {
            // A one-pixel black outline, cut to the map rect at its edges.
            let outlineX = max(marker.x - 1, mapRect.x)
            let outlineY = max(marker.y - 1, mapRect.y)
            let outline = DisplayRect(x: outlineX, y: outlineY,
                                      width: min(marker.x + markerSide + 1, mapRect.x + mapRect.width) - outlineX,
                                      height: min(marker.y + markerSide + 1, mapRect.y + mapRect.height) - outlineY)
            items.append(.fillRect(rect: outline, color: characterOutlineColor))
            items.append(.fillRect(rect: marker, color: characterColor))
        }
        return items
    }

    /// The label on the toggle while `view` is drawn: the view a press
    /// switches to.
    private static func toggleLabel(drawnView view: StreamedWorldMapView) -> String {
        view == .local ? "WORLD" : "LOCAL"
    }

    private static func appendToggle(rect: DisplayRect, drawnView: StreamedWorldMapView,
                                     into items: inout [DisplayItem]) {
        let label = toggleLabel(drawnView: drawnView)
        let textWidth = BitmapFont.textWidth(label)
        items.append(.fillRect(rect: rect, color: toggleFillColor))
        items.append(.strokeRect(rect: rect, color: toggleStrokeColor, lineWidth: 1))
        items.append(.text(rect: DisplayRect(x: rect.x + (rect.width - textWidth) / 2, y: rect.y,
                                             width: textWidth, height: rect.height),
                           runs: [DisplayTextRun(text: label, color: .white, bold: true)],
                           baselineFromTop: BitmapFont.centeredBaseline(inHeight: rect.height)))
        items.append(.hitRegion(rect: rect, actionTag: .toggleWorldMapView))
    }

    /// Map, legend and toggle placement in `fitRect`, or nil when `view` does
    /// not fit. `center` picks the local window; the scale and map rect do not
    /// depend on it. `toggleSide` nil places the legend alone.
    static func layout(view: StreamedWorldMapView, fitRect: DisplayRect, center: CellPosition,
                       toggleSide: Int?) -> Layout? {
        let area = DisplayRect(x: fitRect.x + padding, y: fitRect.y + padding,
                               width: fitRect.width - 2 * padding, height: fitRect.height - 2 * padding)
        switch view {
        case .local: return localLayout(area: area, center: center, toggleSide: toggleSide)
        case .world: return worldLayout(area: area, toggleSide: toggleSide)
        }
    }

    /// The legend goes right of the map when it fits there, else below; when
    /// it fits in neither place, its height is reserved below before the map
    /// is sized.
    private static func worldLayout(area: DisplayRect, toggleSide: Int?) -> Layout? {
        guard let full = grid(width: area.width, height: area.height) else { return nil }
        let mapWidth = full.columns * full.cell
        let mapHeight = full.rows * full.cell
        let beside = blockSize(toggleSide: toggleSide, legendRight: true)
        if mapWidth + legendGap + beside.width <= area.width, toggleSide == nil || beside.height <= area.height {
            return placed(full, originColumn: 0, originRow: 0, area: area,
                          toggleSide: toggleSide, legendRight: true)
        }
        let under = blockSize(toggleSide: toggleSide, legendRight: false)
        guard toggleSide == nil || under.width <= area.width else { return nil }
        let fitsBelow = mapHeight + legendGap + under.height <= area.height
        guard let below = fitsBelow
                ? full : grid(width: area.width, height: area.height - legendGap - under.height) else { return nil }
        return placed(below, originColumn: 0, originRow: 0, area: area,
                      toggleSide: toggleSide, legendRight: false)
    }

    /// The legend goes right of a landscape area's map, below a portrait one;
    /// the window takes the rest.
    private static func localLayout(area: DisplayRect, center: CellPosition, toggleSide: Int?) -> Layout? {
        let legendRight = area.width > area.height
        let block = blockSize(toggleSide: toggleSide, legendRight: legendRight)
        guard block.width <= area.width, block.height <= area.height else { return nil }
        let width = legendRight ? area.width - legendGap - block.width : area.width
        let height = legendRight ? area.height : area.height - legendGap - block.height
        guard let scale = localScales.first(where: {
            width / $0 >= minimumLocalColumns && height / $0 >= minimumLocalRows
        }) else { return nil }
        let columns = min(width / scale, maxLocalColumns)
        let rows = min(height / scale, maxLocalRows)
        // Centred on the character, shifted to stay inside the world.
        let originColumn = min(max(StreamedWorldMap.column(forWorldX: center.x) - columns / 2, 0),
                               StreamedWorldMap.columns - columns)
        let originRow = min(max(StreamedWorldMap.row(forWorldY: center.y) - rows / 2, 0),
                            StreamedWorldMap.rows - rows)
        return placed((step: 1, cell: scale, columns: columns, rows: rows),
                      originColumn: originColumn, originRow: originRow, area: area,
                      toggleSide: toggleSide, legendRight: legendRight)
    }

    private static func toggleWidth(side: Int) -> Int {
        max(side, BitmapFont.textWidth(toggleLabel(drawnView: .local)) + 2 * togglePadding)
    }

    /// Size of the legend plus toggle: stacked when it sits right of the map,
    /// in one line when it sits below.
    private static func blockSize(toggleSide: Int?, legendRight: Bool) -> ComponentSize {
        guard let toggleSide else { return ComponentSize(width: legendWidth, height: legendHeight) }
        let width = toggleWidth(side: toggleSide)
        if legendRight {
            return ComponentSize(width: max(legendWidth, width), height: legendHeight + legendGap + toggleSide)
        }
        return ComponentSize(width: legendWidth + legendGap + width, height: max(legendHeight, toggleSide))
    }

    /// Centres the map and its legend block in `area`.
    private static func placed(_ grid: Grid, originColumn: Int, originRow: Int, area: DisplayRect,
                               toggleSide: Int?, legendRight: Bool) -> Layout {
        let mapWidth = grid.columns * grid.cell
        let mapHeight = grid.rows * grid.cell
        let block = blockSize(toggleSide: toggleSide, legendRight: legendRight)
        let groupWidth = legendRight ? mapWidth + legendGap + block.width : max(mapWidth, block.width)
        let groupHeight = legendRight ? max(mapHeight, block.height) : mapHeight + legendGap + block.height
        let mapX = area.x + (area.width - groupWidth) / 2
        let mapY = area.y + (area.height - groupHeight) / 2
        let legendOrigin = legendRight
            ? ComponentPoint(x: mapX + mapWidth + legendGap, y: mapY)
            : ComponentPoint(x: mapX, y: mapY + mapHeight + legendGap)
        let toggleRect = toggleSide.map { side in
            DisplayRect(x: legendRight ? legendOrigin.x : legendOrigin.x + legendWidth + legendGap,
                        y: legendRight ? legendOrigin.y + legendHeight + legendGap : legendOrigin.y,
                        width: toggleWidth(side: side), height: side)
        }
        return Layout(step: grid.step, cell: grid.cell, columns: grid.columns, rows: grid.rows,
                      originColumn: originColumn, originRow: originRow,
                      mapRect: DisplayRect(x: mapX, y: mapY, width: mapWidth, height: mapHeight),
                      legendOrigin: legendOrigin, toggleRect: toggleRect)
    }

    /// World-view grid for a `width` x `height` area: whole pixels per drawn
    /// cell, the whole world inside the area.
    private static func grid(width: Int, height: Int) -> Grid? {
        guard width > 0, height > 0 else { return nil }
        let fit = min(Double(width) / Double(StreamedWorldMap.columns),
                      Double(height) / Double(StreamedWorldMap.rows))
        let step = max(Int((1 / fit).rounded(.up)), minimumStep)
        let columns = (StreamedWorldMap.columns + step - 1) / step
        let rows = (StreamedWorldMap.rows + step - 1) / step
        let cell = max(1, min(width / columns, height / rows))
        return (step, cell, columns, rows)
    }

    /// One fill per horizontal run of explored drawn cells.
    private static func appendExploredRuns(map: StreamedWorldMap, layout: Layout, into items: inout [DisplayItem]) {
        let wordsPerRow = StreamedWorldMap.wordsPerRow
        var union = [UInt64](repeating: 0, count: wordsPerRow)
        // The words the drawn columns touch.
        let firstWord = layout.originColumn / 64
        let lastWord = min((layout.originColumn + layout.columns * layout.step - 1) / 64, wordsPerRow - 1)
        for drawnRow in 0..<layout.rows {
            // Blocks explored anywhere in this drawn row's block rows.
            for word in firstWord...lastWord { union[word] = 0 }
            let firstRow = layout.originRow + drawnRow * layout.step
            for row in firstRow..<min(firstRow + layout.step, StreamedWorldMap.rows) {
                for word in firstWord...lastWord {
                    union[word] |= map.explored[row * wordsPerRow + word]
                }
            }
            let y = layout.mapRect.y + drawnRow * layout.cell
            var runStart: Int?
            for drawnColumn in 0...layout.columns {
                let first = layout.originColumn + drawnColumn * layout.step
                let explored = drawnColumn < layout.columns
                    && anyBit(in: union, from: first,
                              through: min(first + layout.step, StreamedWorldMap.columns) - 1)
                if explored {
                    if runStart == nil { runStart = drawnColumn }
                } else if let start = runStart {
                    items.append(.fillRect(rect: DisplayRect(x: layout.mapRect.x + start * layout.cell, y: y,
                                                             width: (drawnColumn - start) * layout.cell,
                                                             height: layout.cell),
                                           color: exploredColor))
                    runStart = nil
                }
            }
        }
    }

    /// Whether any of bits `first...last` is set across `words` (bit `n` is
    /// bit `n % 64` of word `n / 64`).
    private static func anyBit(in words: [UInt64], from first: Int, through last: Int) -> Bool {
        for word in (first / 64)...(last / 64) {
            let mask = StreamedWorldMap.mask(from: max(first, word * 64) - word * 64,
                                             through: min(last, word * 64 + 63) - word * 64)
            if words[word] & mask != 0 { return true }
        }
        return false
    }

    /// A `side` x `side` marker centered on the drawn cell holding `cell`'s
    /// block, clamped inside the map rect; nil when the block is outside the
    /// drawn window.
    static func markerRect(for cell: CellPosition, side: Int, layout: Layout) -> DisplayRect? {
        guard let holding = layout.drawnCell(blockColumn: StreamedWorldMap.column(forWorldX: cell.x),
                                             blockRow: StreamedWorldMap.row(forWorldY: cell.y)) else { return nil }
        let drawn = layout.cellRect(column: holding.column, row: holding.row)
        let mapRect = layout.mapRect
        let x = drawn.x + drawn.width / 2 - side / 2
        let y = drawn.y + drawn.height / 2 - side / 2
        return DisplayRect(x: max(mapRect.x, min(x, mapRect.x + mapRect.width - side)),
                           y: max(mapRect.y, min(y, mapRect.y + mapRect.height - side)),
                           width: side, height: side)
    }
}

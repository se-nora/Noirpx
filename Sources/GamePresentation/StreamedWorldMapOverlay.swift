import SimulationCore

/// Pure function building the full-canvas overlay of a streamed run's
/// explored map (`StreamedWorldMap`): the whole world, fog over unexplored
/// blocks, one fill per horizontal run of explored drawn cells, a legend, and
/// spawn and character markers.
///
/// Each drawn cell covers `step` x `step` map blocks, `step` at least
/// `minimumStep`, so the worst case (every other drawn cell explored) stays
/// within the draw budget at any canvas size. A drawn cell is explored when
/// any block in it is.
public enum StreamedWorldMapOverlay {
    static let padding = 16
    /// Smallest `step`: rows * ceil(columns / 2) runs stay under the budget.
    static let minimumStep = 6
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
        let mapRect: DisplayRect
        /// Top-left of the legend's first row.
        let legendOrigin: ComponentPoint

        /// Canvas rect of drawn cell (`column`, `row`).
        func cellRect(column: Int, row: Int) -> DisplayRect {
            DisplayRect(x: mapRect.x + column * cell, y: mapRect.y + row * cell, width: cell, height: cell)
        }
    }

    /// The overlay for `map`. The backdrop covers `screenRect`; the map and
    /// legend fit inside `fitRect` (default `screenRect`), so a caller can keep
    /// them clear of controls drawn above the map.
    public static func makeItems(map: StreamedWorldMap, screenRect: DisplayRect,
                                 character: CellPosition?, fitRect: DisplayRect? = nil) -> [DisplayItem] {
        var items: [DisplayItem] = [.fillRect(rect: screenRect, color: backdropColor)]
        guard let layout = layout(fitRect: fitRect ?? screenRect) else { return items }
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

        items.append(.fillRect(rect: markerRect(for: map.spawn, side: markerSide, layout: layout), color: spawnColor))
        if let character {
            // A one-pixel black outline, cut to the map rect at its edges.
            let marker = markerRect(for: character, side: markerSide, layout: layout)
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

    /// Map and legend placement in `fitRect`, or nil when nothing fits. The
    /// legend goes right of the map when it fits there, else below; when it
    /// fits in neither place, its height is reserved below before the map is
    /// sized.
    static func layout(fitRect: DisplayRect) -> Layout? {
        let area = DisplayRect(x: fitRect.x + padding, y: fitRect.y + padding,
                               width: fitRect.width - 2 * padding, height: fitRect.height - 2 * padding)
        guard let full = grid(width: area.width, height: area.height) else { return nil }
        let mapWidth = full.columns * full.cell
        let mapHeight = full.rows * full.cell
        if mapWidth + legendGap + legendWidth <= area.width {
            let groupWidth = mapWidth + legendGap + legendWidth
            let groupHeight = max(mapHeight, legendHeight)
            let mapX = area.x + (area.width - groupWidth) / 2
            let groupY = area.y + (area.height - groupHeight) / 2
            return Layout(step: full.step, cell: full.cell, columns: full.columns, rows: full.rows,
                          mapRect: DisplayRect(x: mapX, y: groupY, width: mapWidth, height: mapHeight),
                          legendOrigin: ComponentPoint(x: mapX + mapWidth + legendGap, y: groupY))
        }
        let fitsBelow = mapHeight + legendGap + legendHeight <= area.height
        guard let below = fitsBelow
                ? full : grid(width: area.width, height: area.height - legendGap - legendHeight) else { return nil }
        let belowWidth = below.columns * below.cell
        let belowHeight = below.rows * below.cell
        let groupWidth = max(belowWidth, legendWidth)
        let groupHeight = belowHeight + legendGap + legendHeight
        let mapX = area.x + (area.width - groupWidth) / 2
        let mapY = area.y + (area.height - groupHeight) / 2
        return Layout(step: below.step, cell: below.cell, columns: below.columns, rows: below.rows,
                      mapRect: DisplayRect(x: mapX, y: mapY, width: belowWidth, height: belowHeight),
                      legendOrigin: ComponentPoint(x: mapX, y: mapY + belowHeight + legendGap))
    }

    /// Drawn grid for a `width` x `height` area: whole pixels per drawn cell,
    /// the whole world inside the area.
    private static func grid(width: Int, height: Int) -> (step: Int, cell: Int, columns: Int, rows: Int)? {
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
        for drawnRow in 0..<layout.rows {
            // Blocks explored anywhere in this drawn row's block rows.
            for word in 0..<wordsPerRow { union[word] = 0 }
            let firstRow = drawnRow * layout.step
            for row in firstRow..<min(firstRow + layout.step, StreamedWorldMap.rows) {
                for word in 0..<wordsPerRow {
                    union[word] |= map.explored[row * wordsPerRow + word]
                }
            }
            let y = layout.mapRect.y + drawnRow * layout.cell
            var runStart: Int?
            for drawnColumn in 0...layout.columns {
                let explored = drawnColumn < layout.columns && anyBit(in: union,
                                                                     from: drawnColumn * layout.step,
                                                                     through: min((drawnColumn + 1) * layout.step,
                                                                                  StreamedWorldMap.columns) - 1)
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
    /// block, clamped inside the map rect.
    static func markerRect(for cell: CellPosition, side: Int, layout: Layout) -> DisplayRect {
        let drawn = layout.cellRect(column: StreamedWorldMap.column(forWorldX: cell.x) / layout.step,
                                    row: StreamedWorldMap.row(forWorldY: cell.y) / layout.step)
        let mapRect = layout.mapRect
        let x = drawn.x + drawn.width / 2 - side / 2
        let y = drawn.y + drawn.height / 2 - side / 2
        return DisplayRect(x: max(mapRect.x, min(x, mapRect.x + mapRect.width - side)),
                           y: max(mapRect.y, min(y, mapRect.y + mapRect.height - side)),
                           width: side, height: side)
    }
}

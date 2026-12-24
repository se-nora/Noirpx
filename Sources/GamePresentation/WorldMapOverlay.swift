import Foundation
import SimulationCore

/// Pure function for building the full-screen map overlay display list.
public enum WorldMapOverlay {
    /// Builds display-list items for the map overlay.
    /// - Parameters:
    ///   - map: The explored world map.
    ///   - screenRect: Destination pixel rect (full viewport).
    ///   - playerWorldPos: Character position in world cells (for "you are here" marker).
    /// - Returns: Array of DisplayItem painted on top of world.
    public static func makeItems(
        map: WorldMap,
        screenRect: DisplayRect,
        playerWorldPos: CellPosition?
    ) -> [DisplayItem] {
        var items: [DisplayItem] = []

        // Semi-transparent backdrop.
        items.append(.fillRect(rect: screenRect, color: .rgba(10, 10, 20, 245)))

        // Fit the map to the screen with a whole number of pixels per drawn
        // cell, centered. Below one pixel per map cell (a portrait phone
        // canvas), each drawn cell covers a `step` × `step` block of map cells,
        // so the whole map always fits inside `screenRect`.
        let fit = min(Double(screenRect.width) / Double(map.mapWidth),
                      Double(screenRect.height) / Double(map.mapHeight))
        let step = fit >= 1 ? 1 : Int((1 / fit).rounded(.up))
        let cellW = max(Int(fit), 1)
        let cellH = cellW
        let columns = (map.mapWidth + step - 1) / step
        let rows = (map.mapHeight + step - 1) / step
        let mapPixelW = columns * cellW
        let mapPixelH = rows * cellH
        let offsetX = screenRect.x + (screenRect.width - mapPixelW) / 2
        let offsetY = screenRect.y + (screenRect.height - mapPixelH) / 2

        /// Map cells of the drawn cell at column `dx` (x) or row `dy` (y).
        func block(_ index: Int, limit: Int) -> Range<Int> {
            index * step ..< min((index + 1) * step, limit)
        }

        // Map border.
        let borderRect = DisplayRect(
            x: offsetX - 2, y: offsetY - 2,
            width: mapPixelW + 4,
            height: mapPixelH + 4
        )
        items.append(.strokeRect(rect: borderRect, color: .rgba(160, 160, 160, 255), lineWidth: 2))

        // Draw each map cell (row 0 = world bottom; flip vertically for display).
        for dy in 0..<rows {
            // Screen Y: world bottom (my=0) at bottom of map area, world top at top.
            let drawY = offsetY + (rows - 1 - dy) * cellH
            for dx in 0..<columns {
                // The drawn cell shows its first revealed map cell with a point
                // of interest, else its first revealed cell, else fog.
                var shown: (mx: Int, my: Int)?
                var marked: (mx: Int, my: Int, flags: UInt8)?
                search: for my in block(dy, limit: map.mapHeight) {
                    for mx in block(dx, limit: map.mapWidth) where map.isRevealed(mx: mx, my: my) {
                        if shown == nil { shown = (mx, my) }
                        let flags = map.poi(mx: mx, my: my)
                        if flags != 0 { marked = (mx, my, flags); break search }
                    }
                }
                let rect = DisplayRect(
                    x: offsetX + dx * cellW,
                    y: drawY,
                    width: cellW,
                    height: cellH
                )

                if let cell = marked.map({ ($0.mx, $0.my) }) ?? shown {
                    let color = mapCellColor(map: map, mx: cell.0, my: cell.1)
                    items.append(.fillRect(rect: rect, color: color))
                } else {
                    // Fog: very dark, slightly different from background.
                    items.append(.fillRect(rect: rect, color: .rgba(5, 5, 10, 255)))
                }

                // POI marker on explored cells.
                if let marked {
                    let dotSize = max(cellW / 3, 2)
                    let dotX = offsetX + dx * cellW + (cellW - dotSize) / 2
                    let dotY = drawY + (cellH - dotSize) / 2
                    let dotColor = poiColor(flags: marked.flags)
                    items.append(.fillRect(
                        rect: DisplayRect(x: dotX, y: dotY, width: dotSize, height: dotSize),
                        color: dotColor
                    ))
                }
            }
        }

        // Biome boundary lines (horizontal segments across explored cells in boundary rows).
        // Draw after cell grid to appear on top.
        for my in 0..<map.mapHeight where map.isBiomeBoundaryRow(my: my) {
            let dy = my / step
            let drawY = offsetY + (rows - 1 - dy) * cellH - 1 // top edge of the drawn row
            var runStart: Int?
            for dx in 0..<columns {
                if block(dx, limit: map.mapWidth).contains(where: { map.isRevealed(mx: $0, my: my) }) {
                    if runStart == nil { runStart = dx }
                } else if let start = runStart {
                    items.append(.fillRect(
                        rect: DisplayRect(x: offsetX + start * cellW, y: drawY, width: (dx - start) * cellW, height: 1),
                        color: .rgba(180, 180, 180, 255)
                    ))
                    runStart = nil
                }
            }
            if let start = runStart {
                items.append(.fillRect(
                    rect: DisplayRect(x: offsetX + start * cellW, y: drawY, width: (columns - start) * cellW, height: 1),
                    color: .rgba(180, 180, 180, 255)
                ))
            }
        }

        // Character marker.
        if let pos = playerWorldPos {
            let charMapX = map.mapX(forWorldX: pos.x)
            let charMapY = map.mapY(forWorldY: pos.y)
            if charMapX >= 0, charMapX < map.mapWidth, charMapY >= 0, charMapY < map.mapHeight {
                let drawY = offsetY + (rows - 1 - charMapY / step) * cellH
                let charRect = DisplayRect(
                    x: offsetX + (charMapX / step) * cellW + cellW / 4,
                    y: drawY + cellH / 4,
                    width: max(cellW / 2, 1),
                    height: max(cellH / 2, 1)
                )
                items.append(.fillRect(rect: charRect, color: .rgba(0, 255, 128, 255)))
            }
        }

        // Legend: below the map, left-aligned with it, when the screen has room
        // there (portrait canvases); otherwise in the map's top-left corner on
        // its own dark panel so it stays legible over explored cells.
        let legendItems: [(String, DisplayColor)] = [
            ("Gold", .material(.gold)),
            ("Magic Liquid", .material(.magicLiquid)),
            ("Warded wall", .rgba(255, 255, 0, 255)),
            ("Biome", .rgba(180, 180, 180, 255)),
            ("Spawn", .rgba(255, 165, 0, 255)),
        ]
        let legendRowHeight = 14
        let legendWidth = 18 + (legendItems.map { BitmapFont.textWidth($0.0) }.max() ?? 0) + 4
        let legendHeight = legendItems.count * legendRowHeight + 2
        let belowMapY = borderRect.y + borderRect.height + 6
        let legendX: Int
        var legendY: Int
        if belowMapY + legendHeight <= screenRect.y + screenRect.height {
            legendX = offsetX
            legendY = belowMapY + 1
        } else {
            legendX = offsetX
            legendY = offsetY + 6
            items.append(.fillRect(rect: DisplayRect(x: legendX + 2, y: legendY - 4,
                                                     width: legendWidth, height: legendHeight + 2),
                                   color: .rgba(0, 0, 0, 200)))
        }
        for (label, color) in legendItems {
            let swatch = DisplayRect(x: legendX + 6, y: legendY, width: 8, height: 8)
            items.append(.fillRect(rect: swatch, color: color))
            // Conditional one-pixel outline for material legend swatches only
            // (Gold and Magic Liquid). Non-material swatches (Sanctuary, Biome, Spawn) unchanged.
            // Key on the swatch's material fill color, not the display label.
            let isMaterialSwatch = (color == DisplayColor.material(.gold) || color == DisplayColor.material(.magicLiquid))
            if isMaterialSwatch {
                // Determine panel: below-map uses backdrop (10,10,20); on-map uses panel (0,0,0)
                let panelColor: DisplayColor
                if belowMapY + legendHeight <= screenRect.y + screenRect.height {
                    panelColor = DisplayColor.rgba(10, 10, 20, 255)
                } else {
                    panelColor = DisplayColor.rgba(0, 0, 0, 255)
                }
                if let outline = DisplayColor.materialSwatchOutline(fill: color, against: panelColor) {
                    items.append(.strokeRect(rect: swatch, color: outline, lineWidth: 1))
                }
            }
            let textRect = DisplayRect(x: legendX + 18, y: legendY - 1,
                                       width: BitmapFont.textWidth(label), height: 10)
            items.append(.text(rect: textRect,
                              runs: [DisplayTextRun(text: label, color: .white)],
                              baselineFromTop: BitmapFont.centeredBaseline(inHeight: textRect.height)))
            legendY += legendRowHeight
        }

        return items
    }

    private static func mapCellColor(map: WorldMap, mx: Int, my: Int) -> DisplayColor {
        let flags = map.poi(mx: mx, my: my)
        if flags & WorldMap.POI.gold.rawValue != 0 { return .material(.gold) }
        if flags & WorldMap.POI.magicLiquid.rawValue != 0 { return .material(.magicLiquid) }
        if flags & WorldMap.POI.sanctuaryWall.rawValue != 0 { return .rgba(255, 255, 0, 255) }
        if flags & WorldMap.POI.spawnPad.rawValue != 0 { return .rgba(255, 165, 0, 255) }
        // Default explored color: sampled material color — neutral sand tone.
        return .rgba(200, 180, 120, 255)
    }

    private static func poiColor(flags: UInt8) -> DisplayColor {
        if flags & WorldMap.POI.gold.rawValue != 0 { return .material(.gold) }
        if flags & WorldMap.POI.magicLiquid.rawValue != 0 { return .material(.magicLiquid) }
        if flags & WorldMap.POI.sanctuaryWall.rawValue != 0 { return .rgba(255, 255, 0, 255) }
        if flags & WorldMap.POI.spawnPad.rawValue != 0 { return .rgba(255, 165, 0, 255) }
        return .white
    }
}
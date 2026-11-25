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

        // Compute scale: fit map to screen with uniform scale, centered.
        // Use integer cell size first to avoid grid overflow.
        let scaleX = Double(screenRect.width) / Double(map.mapWidth)
        let scaleY = Double(screenRect.height) / Double(map.mapHeight)
        let scale = min(scaleX, scaleY)
        let cellW = max(Int(scale.rounded()), 1)
        let cellH = max(Int(scale.rounded()), 1)
        let mapPixelW = map.mapWidth * cellW
        let mapPixelH = map.mapHeight * cellH
        let offsetX = screenRect.x + (screenRect.width - mapPixelW) / 2
        let offsetY = screenRect.y + (screenRect.height - mapPixelH) / 2

        // Map border.
        let borderRect = DisplayRect(
            x: offsetX - 2, y: offsetY - 2,
            width: mapPixelW + 4,
            height: mapPixelH + 4
        )
        items.append(.strokeRect(rect: borderRect, color: .rgba(160, 160, 160, 255), lineWidth: 2))

        // Draw each map cell (row 0 = world bottom; flip vertically for display).
        for my in 0..<map.mapHeight {
            // Screen Y: world bottom (my=0) at bottom of map area, world top at top.
            let drawY = offsetY + (map.mapHeight - 1 - my) * cellH
            for mx in 0..<map.mapWidth {
                let explored = map.isRevealed(mx: mx, my: my)
                let rect = DisplayRect(
                    x: offsetX + mx * cellW,
                    y: drawY,
                    width: cellW,
                    height: cellH
                )

                if explored {
                    let color = mapCellColor(map: map, mx: mx, my: my)
                    items.append(.fillRect(rect: rect, color: color))
                } else {
                    // Fog: very dark, slightly different from background.
                    items.append(.fillRect(rect: rect, color: .rgba(5, 5, 10, 255)))
                }

                // POI marker on explored cells.
                if explored {
                    let flags = map.poi(mx: mx, my: my)
                    if flags != 0 {
                        let dotSize = max(cellW / 3, 2)
                        let dotX = offsetX + mx * cellW + (cellW - dotSize) / 2
                        let dotY = drawY + (cellH - dotSize) / 2
                        let dotColor = poiColor(flags: flags)
                        items.append(.fillRect(
                            rect: DisplayRect(x: dotX, y: dotY, width: dotSize, height: dotSize),
                            color: dotColor
                        ))
                    }
                }
            }
        }

        // Biome boundary lines (horizontal segments across explored cells in boundary rows).
        // Draw after cell grid to appear on top.
        for my in 0..<map.mapHeight where map.isBiomeBoundaryRow(my: my) {
            let drawY = offsetY + (map.mapHeight - 1 - my) * cellH - 1 // top edge of the map row
            var runStart: Int?
            for mx in 0..<map.mapWidth {
                if map.isRevealed(mx: mx, my: my) {
                    if runStart == nil { runStart = mx }
                } else if let start = runStart {
                    let lineX = offsetX + start * cellW
                    let lineW = (mx - start) * cellW
                    items.append(.fillRect(
                        rect: DisplayRect(x: lineX, y: drawY, width: lineW, height: 1),
                        color: .rgba(180, 180, 180, 255)
                    ))
                    runStart = nil
                }
            }
            if let start = runStart {
                let lineX = offsetX + start * cellW
                let lineW = (map.mapWidth - start) * cellW
                items.append(.fillRect(
                    rect: DisplayRect(x: lineX, y: drawY, width: lineW, height: 1),
                    color: .rgba(180, 180, 180, 255)
                ))
            }
        }

        // Character marker.
        if let pos = playerWorldPos {
            let charMapX = map.mapX(forWorldX: pos.x)
            let charMapY = map.mapY(forWorldY: pos.y)
            if charMapX >= 0, charMapX < map.mapWidth, charMapY >= 0, charMapY < map.mapHeight {
                let drawY = offsetY + (map.mapHeight - 1 - charMapY) * cellH
                let charRect = DisplayRect(
                    x: offsetX + charMapX * cellW + cellW / 4,
                    y: drawY + cellH / 4,
                    width: max(cellW / 2, 1),
                    height: max(cellH / 2, 1)
                )
                items.append(.fillRect(rect: charRect, color: .rgba(0, 255, 128, 255)))
            }
        }

        // Legend (top-left inside border).
        let legendItems: [(String, DisplayColor)] = [
            ("Gold", .material(.gold)),
            ("Magic Liquid", .material(.magicLiquid)),
            ("Sanctuary", .rgba(255, 255, 0, 255)),
            ("Biome", .rgba(180, 180, 180, 255)),
            ("Spawn", .rgba(255, 165, 0, 255)),
            ("Goal", .rgba(255, 0, 255, 255)),
        ]
        var legendY = offsetY + 6
        for (label, color) in legendItems {
            let swatch = DisplayRect(x: offsetX + 6, y: legendY, width: 8, height: 8)
            items.append(.fillRect(rect: swatch, color: color))
            let textRect = DisplayRect(x: offsetX + 18, y: legendY - 1,
                                       width: BitmapFont.textWidth(label), height: 10)
            items.append(.text(rect: textRect,
                              runs: [DisplayTextRun(text: label, color: .white)],
                              baselineFromTop: 0))
            legendY += 14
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
        if flags & WorldMap.POI.goal.rawValue != 0 { return .rgba(255, 0, 255, 255) }
        return .white
    }
}
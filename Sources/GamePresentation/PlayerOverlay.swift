import Foundation
import SimulationCore

/// The flat player block and the hazard marks drawn over it.
enum PlayerOverlay {
    /// A marked cell: its pixel index and its world-locked checker parity (0 or 1).
    struct Mark: Equatable {
        let index: Int
        let parity: Int
    }

    /// Color of every block cell, 0xAABBGGRR.
    static let blockColor: UInt32 = 0xffe6e2b4

    /// The player's lower-left cell for a camera target on the player's center.
    static func origin(cameraTarget: SIMD2<Float>) -> CellPosition {
        CellPosition(x: Int(cameraTarget.x.rounded()) - FixtureCharacter.width / 2,
                     y: Int(cameraTarget.y.rounded()) - FixtureCharacter.height / 2)
    }

    /// Whether a cell shows a hazard mark: fire and burning oil inside the
    /// player's box, burning pitch inside it or touching one of its sides
    /// (not its corners).
    static func isMarkCell(material: Material, isBurning: Bool, worldX: Int, worldY: Int,
                           player: CellPosition) -> Bool {
        switch material {
        case .fire: break
        case .oil, .pitch: guard isBurning else { return false }
        default: return false
        }
        let columns = player.x..<player.x + FixtureCharacter.width
        let rows = player.y..<player.y + FixtureCharacter.height
        if columns.contains(worldX) && rows.contains(worldY) { return true }
        guard material == .pitch else { return false }
        return (columns.contains(worldX) && (worldY == rows.lowerBound - 1 || worldY == rows.upperBound))
            || (rows.contains(worldY) && (worldX == columns.lowerBound - 1 || worldX == columns.upperBound))
    }

    /// The marks of `player` that a camera centered on (`cameraX`, `cameraY`)
    /// shows in a buffer of `columns` x `rows` pixels, by `isMarkCell`. A cell
    /// outside the world or in a chunk the snapshot does not hold has none.
    static func hazardMarks(in snapshot: SimulationSnapshot, player: CellPosition, cameraX: Int, cameraY: Int,
                            columns: Int, rows: Int) -> [Mark] {
        var marks: [Mark] = []
        // One cell more on each side, where burning pitch still marks.
        for worldY in (player.y - 1)...(player.y + FixtureCharacter.height) {
            for worldX in (player.x - 1)...(player.x + FixtureCharacter.width) {
                let x = worldX - cameraX + columns / 2
                let y = rows / 2 - 1 - worldY + cameraY
                guard (0..<columns).contains(x), (0..<rows).contains(y) else { continue }
                let cell = CellPosition(x: worldX, y: worldY)
                guard let material = try? snapshot.material(at: cell),
                      let thermal = try? snapshot.thermalState(at: cell),
                      isMarkCell(material: material, isBurning: thermal.isBurning, worldX: worldX, worldY: worldY,
                                 player: player) else { continue }
                marks.append(Mark(index: y * columns + x, parity: (worldX ^ worldY) & 1))
            }
        }
        return marks
    }

    /// Fills the player's box, clipped to the buffer.
    static func drawBlock(at player: CellPosition, into pixels: inout [UInt32],
                          width: Int, height: Int, camX: Int, camY: Int) {
        for dy in 0..<FixtureCharacter.height {
            for dx in 0..<FixtureCharacter.width {
                let x = player.x + dx - camX + width / 2
                let y = height / 2 - 1 - player.y - dy + camY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                pixels[y * width + x] = blockColor.littleEndian
            }
        }
    }

    /// Colors each mark black or white: the better contrast against its
    /// unmarked neighbors, or a checker where every neighbor is marked. Call it
    /// after everything the marks must contrast with is drawn.
    static func drawMarks(_ marks: [Mark], into pixels: inout [UInt32], width: Int, height: Int) {
        let marked = Set(marks.map(\.index))
        for mark in marks {
            let x = mark.index % width
            let y = mark.index / width
            var neighbors: [Int] = []
            if x > 0 { neighbors.append(mark.index - 1) }
            if x + 1 < width { neighbors.append(mark.index + 1) }
            if y > 0 { neighbors.append(mark.index - width) }
            if y + 1 < height { neighbors.append(mark.index + width) }
            let color: UInt32
            let visible = neighbors.filter { !marked.contains($0) }
            if !visible.isEmpty {
                let values = visible.map { luminance(UInt32(littleEndian: pixels[$0])) }
                let black = values.map { ($0 + 0.05) / 0.05 }.min() ?? 1
                let white = values.map { 1.05 / ($0 + 0.05) }.min() ?? 1
                color = white >= black ? 0xffffffff : 0xff000000
            } else {
                color = mark.parity == 0 ? 0xff000000 : 0xffffffff
            }
            pixels[mark.index] = color.littleEndian
        }
    }

    /// Relative luminance (0...1) of a 0xAABBGGRR sRGB color.
    private static func luminance(_ color: UInt32) -> Double {
        func linear(_ component: UInt32) -> Double {
            let value = Double(component) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color & 0xff)
            + 0.7152 * linear((color >> 8) & 0xff)
            + 0.0722 * linear((color >> 16) & 0xff)
    }
}

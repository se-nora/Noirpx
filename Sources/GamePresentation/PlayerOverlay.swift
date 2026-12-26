import Foundation
import SimulationCore

/// The hazard marks: whole cells drawn over the player's box so that fire on
/// her can be read. She is drawn by `WitchLayer`, never here.
enum PlayerOverlay {
    /// A marked cell: its pixel index and its world-locked checker parity (0 or 1).
    struct Mark: Equatable {
        let index: Int
        let parity: Int
    }

    /// Middle tone of the witch's robe, 0xAABBGGRR. It stands for her in the
    /// contrast of a mark, because her picture is not in the cell buffer.
    static let robeTone: UInt32 = 0xff502a38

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

    /// Colors each mark black or white: the better contrast against its
    /// unmarked neighbors, or a checker where every neighbor is marked. A
    /// neighbor in the box of `player`, projected by a camera centered on
    /// (`cameraX`, `cameraY`), counts as `robeTone`. Call it after everything
    /// else the marks must contrast with is drawn.
    static func drawMarks(_ marks: [Mark], player: CellPosition, cameraX: Int, cameraY: Int,
                          into pixels: inout [UInt32], width: Int, height: Int) {
        let left = player.x - cameraX + width / 2
        let bottom = height / 2 - 1 - player.y + cameraY
        let boxColumns = left..<left + FixtureCharacter.width
        let boxRows = bottom - FixtureCharacter.height + 1..<bottom + 1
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
                let values = visible.map { index in
                    let isRobe = boxColumns.contains(index % width) && boxRows.contains(index / width)
                    return luminance(isRobe ? robeTone : UInt32(littleEndian: pixels[index]))
                }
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

import Foundation
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// Every creature kind to look at. Opt-in: a skipped run is no evidence.
final class CreatureFigureEvidenceTests: XCTestCase {
    private typealias Pictures = CreatureFigurePictures

    private struct Background {
        let name: String
        let color: SIMD4<UInt8>
    }

    /// An opaque image that pictures are put on.
    private struct Sheet {
        let width, height: Int
        private var pixels: [UInt8]

        init(width: Int, height: Int, color: SIMD4<UInt8>) {
            (self.width, self.height) = (width, height)
            pixels = []
            pixels.reserveCapacity(4 * width * height)
            for _ in 0..<(width * height) { pixels += [color.x, color.y, color.z, 255] }
        }

        mutating func fill(x: Int, y: Int, size: Int, _ color: SIMD4<UInt8>) {
            for row in max(y, 0)..<max(min(y + size, height), 0) {
                for column in max(x, 0)..<max(min(x + size, width), 0) {
                    let start = 4 * (row * width + column)
                    (pixels[start], pixels[start + 1], pixels[start + 2]) = (color.x, color.y, color.z)
                }
            }
        }

        /// Alpha is only a mark: every pixel that is not empty covers the sheet.
        mutating func paste(_ pixelAt: (Int, Int) -> SIMD4<UInt8>, columns: Int, rows: Int, x: Int, y: Int, scale: Int) {
            for row in 0..<rows {
                for column in 0..<columns {
                    let color = pixelAt(column, row)
                    if color.w != 0 { fill(x: x + scale * column, y: y + scale * row, size: scale, color) }
                }
            }
        }

        mutating func write(_ text: String, x: Int, y: Int) {
            for (index, character) in text.enumerated() {
                for (row, bits) in BitmapFont.glyph(character).enumerated() {
                    for column in 0..<BitmapFont.glyphWidth where bits & (128 >> UInt8(column)) != 0 {
                        fill(x: x + BitmapFont.glyphWidth * index + column, y: y + row, size: 1,
                             SIMD4(255, 255, 255, 255))
                    }
                }
            }
        }

        func save(to path: String) throws {
            try PNGWriter.write(pixels, width: width, height: height, to: path)
        }
    }

    private static let backgrounds = [Background(name: "lit", color: SIMD4(112, 121, 139, 255)),
                                      Background(name: "dark", color: SIMD4(30, 27, 34, 255))]
    private static let enlargement = 5
    private static let lineUpEnlargement = 4
    private static let kindsPerSheet = 6
    private static let labelHeight = 10

    /// NOIRPX_CREATURE_FIGURE_SHEET=<absolute dir> writes, over a lit stone and a
    /// dark cave colour, `lit-1.png` to `dark-4.png` with 6 kinds each and
    /// `lit-line-up.png` and `dark-line-up.png` with all kinds and the witch. A kind
    /// has two rows, facing right and left, with 1x beside 6x: idle, walking,
    /// a step later, winding up (blank for a kind that does not), attacking,
    /// flashing from a hit, frozen, dying. Worms are coiled up to fit.
    func testWriteSheets() throws {
        guard let path = ProcessInfo.processInfo.environment["NOIRPX_CREATURE_FIGURE_SHEET"] else {
            throw XCTSkip("Set NOIRPX_CREATURE_FIGURE_SHEET=<absolute dir> to write the creature sheets.")
        }
        guard path.hasPrefix("/") else {
            return XCTFail("NOIRPX_CREATURE_FIGURE_SHEET must be an absolute path, not \(path)")
        }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let kinds = Creature.Kind.allCases
        for background in Self.backgrounds {
            for (number, first) in stride(from: 0, to: kinds.count, by: Self.kindsPerSheet).enumerated() {
                let sheet = Self.sheet(of: Array(kinds[first..<min(first + Self.kindsPerSheet, kinds.count)]),
                                       over: background)
                try sheet.save(to: "\(path)/\(background.name)-\(number + 1).png")
            }
            try Self.lineUp(of: kinds, over: background).save(to: "\(path)/\(background.name)-line-up.png")
        }
    }

    private static func sheet(of kinds: [Creature.Kind], over background: Background) -> Sheet {
        let rows = kinds.flatMap { kind in
            [1, -1].map { facing in
                (name: facing > 0 ? "\(kind)" : "", pictures: Pictures.Act.allCases.map { act in
                    Pictures.creature(kind, act, facing: facing).map { Pictures.coiled($0) }
                        .flatMap(Pictures.published).map { cropped(Pictures.draw($0)) }
                })
            }
        }
        let widths = Pictures.Act.allCases.indices.map { column in
            rows.map { $0.pictures[column]?.width ?? 0 }.max()! + 1
        }
        let heights = rows.map { row in row.pictures.map { $0?.height ?? 0 }.max()! + 1 }
        let scales = 1 + enlargement
        var sheet = Sheet(width: scales * widths.reduce(0, +),
                          height: enlargement * heights.reduce(0, +) + labelHeight * kinds.count,
                          color: background.color)
        var y = 0
        for (row, height) in zip(rows, heights) {
            if !row.name.isEmpty {
                sheet.write(row.name, x: 2, y: y + 1)
                y += labelHeight
            }
            var x = 0
            for (picture, width) in zip(row.pictures, widths) {
                if let picture {
                    let top = height - picture.height
                    sheet.paste(picture.rgba, columns: picture.width, rows: picture.height, x: x,
                                y: y + enlargement * height - picture.height, scale: 1)
                    sheet.paste(picture.rgba, columns: picture.width, rows: picture.height, x: x + width,
                                y: y + enlargement * top, scale: enlargement)
                }
                x += scales * width
            }
            y += enlargement * height
        }
        return sheet
    }

    /// All kinds idle at 4x and the witch, on common ground lines, at most 1600
    /// pixels wide, then the same rows at 1x.
    private static func lineUp(of kinds: [Creature.Kind], over background: Background) -> Sheet {
        var figures = kinds.compactMap { kind in
            Pictures.creature(kind, .idle, facing: 1).flatMap(Pictures.published).map {
                (name: "\(kind)", picture: cropped(Pictures.draw($0)))
            }
        }
        let witch = WitchRasterizerFixtures.draw(WitchRasterizerFixtures.worldJoints(WitchRasterizerFixtures.reference))
        figures.append((name: "witch", picture: cropped(Pictures.Picture(
            left: 0, top: 0, width: WitchRasterizer.width, height: WitchRasterizer.height, pixels: witch.pixels))))
        let widest = 1600 / lineUpEnlargement, gap = 3
        var rows: [[(name: String, picture: Pictures.Picture)]] = [[]]
        var used = 0
        for figure in figures {
            let width = max(figure.picture.width, (BitmapFont.textWidth(figure.name) + 3) / lineUpEnlargement) + gap
            if used + width > widest {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append(figure)
            used += width
        }
        let heights = rows.map { row in row.map(\.picture.height).max()! + gap }
        var sheet = Sheet(width: 1600, height: (lineUpEnlargement + 1) * heights.reduce(0, +) + labelHeight * rows.count,
                          color: background.color)
        var y = 0
        for scale in [lineUpEnlargement, 1] {
            for (row, height) in zip(rows, heights) {
                var x = 0
                for figure in row {
                    let picture = figure.picture
                    sheet.paste(picture.rgba, columns: picture.width, rows: picture.height, x: x,
                                y: y + scale * (height - picture.height), scale: scale)
                    if scale > 1 { sheet.write(figure.name, x: x, y: y + scale * height + 1) }
                    x += scale * (max(picture.width, (BitmapFont.textWidth(figure.name) + 3) / lineUpEnlargement) + gap)
                }
                y += scale * height + (scale > 1 ? labelHeight : 0)
            }
        }
        return sheet
    }

    /// Without the empty rows and columns around the figure.
    private static func cropped(_ picture: Pictures.Picture) -> Pictures.Picture {
        let painted = picture.painted
        guard let left = painted.map(\.x).min(), let right = painted.map(\.x).max(),
              let top = painted.map(\.y).min(), let bottom = painted.map(\.y).max() else { return picture }
        var pixels: [UInt8] = []
        for row in top...bottom {
            for column in left...right {
                let color = picture.rgba(column: column, row: row)
                pixels += [color.x, color.y, color.z, color.w]
            }
        }
        return Pictures.Picture(left: picture.left + left, top: picture.top - top, width: right - left + 1,
                                height: bottom - top + 1, pixels: pixels)
    }
}

import XCTest
@testable import GamePresentation
import SimulationCore

/// The exact picture of the reference pose, in all 36864 bytes. The same pins
/// hold in Debug and Release.
///
/// `.` empty, `o` outline, `01234` cloth, `abc` skin, `hij` hair, `lmn` leather,
/// `wxy` wood, `-+*` glow, `fF` green, `B` buckle, each from dark to light.
final class WitchRasterizerPinTests: XCTestCase {
    private typealias Fixtures = WitchRasterizerFixtures

    /// A picture cropped to the pixels that are not empty.
    private struct Pin: Equatable {
        let firstColumn: Int
        let firstRow: Int
        let origin: CellPosition
        let rows: [String]
    }

    func testReferencePoseFacingRight() {
        check(Fixtures.draw(Fixtures.worldJoints(Fixtures.reference)), against: Self.right)
    }

    func testReferencePoseFacingLeft() {
        check(Fixtures.draw(Fixtures.worldJoints(Fixtures.reference, facing: .left), facing: .left),
              against: Self.left)
    }

    func testReferencePoseWithoutTheHat() {
        check(Fixtures.draw(Fixtures.worldJoints(Fixtures.reference), isHatWorn: false), against: Self.hatless)
    }

    func testReferencePoseWithoutTheWand() {
        check(Fixtures.draw(Fixtures.worldJoints(Fixtures.reference), isWandHeld: false), against: Self.wandless)
    }

    // MARK: - Pins

    private static let right = Pin(firstColumn: 40, firstRow: 8, origin: CellPosition(x: -9, y: -6), rows: [
        ".......o................",
        "......o2o...............",
        "......o20o..............",
        ".....o221o..............",
        ".....o2111o.............",
        "....o221110o............",
        "....o211111o............",
        "....ommmmmBBo...........",
        "..ooommmmmBBmo..........",
        ".o222222222221ooooo.....",
        "o221111111111122220o....",
        "o211111111111111110o....",
        "o000011111111111110o....",
        ".ooihh0000000000000o....",
        "..oiiiiiiibbhoohooo.....",
        ".oiiiiiiibbbboobo.......",
        "..oiiiiibbbbboobo.......",
        ".ojjiiibbbbbboobo.......",
        ".ojiibbbbbbbbccbo.......",
        ".ojiibbbbbbaacco...--+--",
        ".ojiiibbbbbaabbo...-+*+-",
        ".ojii332b33bb21o...+***+",
        ".ojii3223322221o..o-+*+-",
        ".ojii3233222121o..o--+--",
        "ojjiimm32222121o..oywwo.",
        ".oiihmmm2222121o..oywo..",
        "..ohh3mm3222221o.oyywo..",
        "...oo32m3222211oooccwo..",
        "....o322m222211o2ccbao..",
        "....o322m32222222cbbao..",
        "....o322232222222aaaao..",
        "....o3222222222222mmo...",
        "....o32222222222mmmmo...",
        "...onnmmmmm222mmmmmo....",
        "..omnnFmmmBBmmmmmmmo....",
        "..oFFfffmmBBmmmmmoo.....",
        "..oFffffmmmmmmmmo.......",
        "..oFffff22222221o.......",
        "..oFfff212212221o.......",
        "..oFfff112211221o.......",
        ".oFFfff112211221o.......",
        ".oFffff122211221o.......",
        "..offff122221122o.......",
        "..o3ff12222211221o......",
        "..o32112222211221o......",
        ".o332112222221221o......",
        ".o3221222222212210o.....",
        ".o3111222221112211o.....",
        ".o11ooo22211111121o.....",
        "..oo...o2111111111o.....",
        "........o11111111o......",
        "........o11111111o......",
        "........o11111111o......",
        "........o11111111o......",
        ".......omml1nnn1o.......",
        ".......omll1nmmlo.......",
        "......ommlllnmllo.......",
        "......omlllnnml1o.......",
        ".....ommlllnmmlo........",
        ".....omlllonmmloooo.....",
        "....ommmmmnnnnnnnnlo....",
        "...ommllllnmmmmmmllo....",
        "....olllllllllllllo.....",
        ".....ooooooooooooo......",
    ])
    private static let left = Pin(firstColumn: 36, firstRow: 8, origin: CellPosition(x: -9, y: -6), rows: [
        "................o.......",
        "...............o0o......",
        "..............o22o......",
        "..............o210o.....",
        ".............o2211o.....",
        "............o221110o....",
        "............o211110o....",
        "...........oBBmmmmmo....",
        "..........omBBmmmmmooo..",
        ".....ooooo222222222222o.",
        "....o222222211111111110o",
        "....o211111111111111110o",
        "....o211111111111000000o",
        "....o0000000000000hhioo.",
        ".....ooohoohbbiiiiiiio..",
        ".......oboobbbbiiiiiiio.",
        ".......oboobbbbbiiiiio..",
        ".......oboobbbbbbiiiiho.",
        ".......obccbbbbbbbbiiho.",
        "--+--...occaabbbbbbiiho.",
        "-+*+-...obbaabbbbbiiiho.",
        "+***+...o33bb33b221iiho.",
        "-+*+-o..o3223322221iiho.",
        "--+--o..o3233222121iiio.",
        ".oyxwo..o32322211mmiihho",
        "..oxxo..o3232221mmmihho.",
        "..oyxwo.o3232221mm1hho..",
        "..oyccooo3332211m21oo...",
        "..occba2o332221m221o....",
        "..ocbba22222221m221o....",
        "..oaaaa222222112221o....",
        "...omm2222222222221o....",
        "...ommmm22222222221o....",
        "....ommmmm222mmmmmnno...",
        "....ommmmmmmBBmmmFnnmo..",
        ".....oommmmmBBmmFFfffo..",
        ".......ommmmmmmmFffffo..",
        ".......o32222222Fffffo..",
        ".......o322212212ffffo..",
        ".......o322112211Ffffo..",
        ".......o322112211Fffffo.",
        ".......o322122221Fffffo.",
        ".......o321122221Ffffo..",
        "......o33211222221ff1o..",
        "......o32211222221122o..",
        "......o322122222211221o.",
        ".....o2322122222221221o.",
        ".....o1311122222111221o.",
        ".....o11111122211ooo11o.",
        ".....o1111111211o...oo..",
        ".....o111111111o........",
        "......o1111111o.........",
        "......o11111111o........",
        "......o11111111o........",
        ".......o1nnl1mmlo.......",
        ".......onnml1mllo.......",
        ".......onmmmmmlllo......",
        ".......o1mmmlllllo......",
        "........onmmlmllllo.....",
        ".....oooonmmlollllo.....",
        "....onnnnnnnnlmmmmmo....",
        "....onmmmmmmmlllllllo...",
        ".....olllllllllllllo....",
        "......ooooooooooooo.....",
    ])
    private static let hatless = Pin(firstColumn: 40, firstRow: 16, origin: CellPosition(x: -9, y: -6), rows: [
        ".......oooooo...........",
        ".....oojjjjjjo..........",
        "....ojjjiiiiiio.........",
        "...ojjjiiiiiiiio........",
        "..ojjjiiiiiiiiiho.......",
        "..oihhhhhhhiiiiho.......",
        "..oiiiiiiibbhooho.......",
        ".oiiiiiiibbbboobo.......",
        "..oiiiiibbbbboobo.......",
        ".ojjiiibbbbbboobo.......",
        ".ojiibbbbbbbbccbo.......",
        ".ojiibbbbbbaacco...--+--",
        ".ojiiibbbbbaabbo...-+*+-",
        ".ojii332b33bb21o...+***+",
        ".ojii3223322221o..o-+*+-",
        ".ojii3233222121o..o--+--",
        "ojjiimm32222121o..oywwo.",
        ".oiihmmm2222121o..oywo..",
        "..ohh3mm3222221o.oyywo..",
        "...oo32m3222211oooccwo..",
        "....o322m222211o2ccbao..",
        "....o322m32222222cbbao..",
        "....o322232222222aaaao..",
        "....o3222222222222mmo...",
        "....o32222222222mmmmo...",
        "...onnmmmmm222mmmmmo....",
        "..omnnFmmmBBmmmmmmmo....",
        "..oFFfffmmBBmmmmmoo.....",
        "..oFffffmmmmmmmmo.......",
        "..oFffff22222221o.......",
        "..oFfff212212221o.......",
        "..oFfff112211221o.......",
        ".oFFfff112211221o.......",
        ".oFffff122211221o.......",
        "..offff122221122o.......",
        "..o3ff12222211221o......",
        "..o32112222211221o......",
        ".o332112222221221o......",
        ".o3221222222212210o.....",
        ".o3111222221112211o.....",
        ".o11ooo22211111121o.....",
        "..oo...o2111111111o.....",
        "........o11111111o......",
        "........o11111111o......",
        "........o11111111o......",
        "........o11111111o......",
        ".......omml1nnn1o.......",
        ".......omll1nmmlo.......",
        "......ommlllnmllo.......",
        "......omlllnnml1o.......",
        ".....ommlllnmmlo........",
        ".....omlllonmmloooo.....",
        "....ommmmmnnnnnnnnlo....",
        "...ommllllnmmmmmmllo....",
        "....olllllllllllllo.....",
        ".....ooooooooooooo......",
    ])
    private static let wandless = Pin(firstColumn: 40, firstRow: 8, origin: CellPosition(x: -9, y: -6), rows: [
        ".......o..............",
        "......o2o.............",
        "......o20o............",
        ".....o221o............",
        ".....o2111o...........",
        "....o221110o..........",
        "....o211111o..........",
        "....ommmmmBBo.........",
        "..ooommmmmBBmo........",
        ".o222222222221ooooo...",
        "o221111111111122220o..",
        "o211111111111111110o..",
        "o000011111111111110o..",
        ".ooihh0000000000000o..",
        "..oiiiiiiibbhoohooo...",
        ".oiiiiiiibbbboobo.....",
        "..oiiiiibbbbboobo.....",
        ".ojjiiibbbbbboobo.....",
        ".ojiibbbbbbbbccbo.....",
        ".ojiibbbbbbaacco......",
        ".ojiiibbbbbaabbo......",
        ".ojii332b33bb21o......",
        ".ojii3223322221o......",
        ".ojii3233222121o......",
        "ojjiimm32222121o......",
        ".oiihmmm2222121o......",
        "..ohh3mm3222221o..oo..",
        "...oo32m3222211ooocco.",
        "....o322m222211o2ccbao",
        "....o322m32222222cbbao",
        "....o322232222222aaaao",
        "....o3222222222222ooo.",
        "....o32222222222oo....",
        "...onnmmmmm222mmo.....",
        "..omnnFmmmBBmmmmmo....",
        "..oFFfffmmBBmmmmmo....",
        "..oFffffmmmmmmmmo.....",
        "..oFffff22222221o.....",
        "..oFfff212212221o.....",
        "..oFfff112211221o.....",
        ".oFFfff112211221o.....",
        ".oFffff122211221o.....",
        "..offff122221122o.....",
        "..o3ff12222211221o....",
        "..o32112222211221o....",
        ".o332112222221221o....",
        ".o3221222222212210o...",
        ".o3111222221112211o...",
        ".o11ooo22211111121o...",
        "..oo...o2111111111o...",
        "........o11111111o....",
        "........o11111111o....",
        "........o11111111o....",
        "........o11111111o....",
        ".......omml1nnn1o.....",
        ".......omll1nmmlo.....",
        "......ommlllnmllo.....",
        "......omlllnnml1o.....",
        ".....ommlllnmmlo......",
        ".....omlllonmmloooo...",
        "....ommmmmnnnnnnnnlo..",
        "...ommllllnmmmmmmllo..",
        "....olllllllllllllo...",
        ".....ooooooooooooo....",
    ])

    // MARK: - Comparison

    private func check(_ picture: Fixtures.Picture, against pin: Pin, line: UInt = #line) {
        XCTAssertEqual(picture.origin, pin.origin, line: line)
        let expected = Self.pixels(of: pin)
        XCTAssertEqual(expected.count, WitchRasterizer.byteCount, line: line)
        XCTAssertTrue(picture.pixels == expected, "the picture is now\n\(Self.art(of: picture))", line: line)
    }

    private static func pixels(of pin: Pin) -> [UInt8] {
        let colors = Dictionary(uniqueKeysWithValues:
            (Fixtures.glowColors + Fixtures.litColors).map { ($0.character, $0.rgba) })
        var pixels = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
        for (rowOffset, row) in pin.rows.enumerated() {
            for (columnOffset, character) in row.enumerated() where character != "." {
                guard let rgba = colors[character] else {
                    XCTFail("\(character) is not in the character map")
                    continue
                }
                let row = pin.firstRow + rowOffset, column = pin.firstColumn + columnOffset
                let start = 4 * (row * WitchRasterizer.width + column)
                pixels.replaceSubrange(start..<(start + 4), with: rgba)
            }
        }
        return pixels
    }

    /// The picture in the form of a pin. `?` is a colour that is not listed.
    private static func art(of picture: Fixtures.Picture) -> String {
        let colors = Fixtures.glowColors + Fixtures.litColors
        let columns = (0..<WitchRasterizer.width).filter { column in
            (0..<WitchRasterizer.height).contains { !picture.isEmpty(column: column, row: $0) }
        }
        let rows = (0..<WitchRasterizer.height).filter { row in
            (0..<WitchRasterizer.width).contains { !picture.isEmpty(column: $0, row: row) }
        }
        guard let firstColumn = columns.first, let lastColumn = columns.last,
              let firstRow = rows.first, let lastRow = rows.last else { return "empty" }
        let lines = (firstRow...lastRow).map { row in
            let characters = (firstColumn...lastColumn).map { column -> Character in
                let rgba = picture.rgba(column: column, row: row)
                return rgba == [0, 0, 0, 0] ? "." : colors.first { $0.rgba == rgba }?.character ?? "?"
            }
            return "\"" + String(characters) + "\","
        }
        return "firstColumn: \(firstColumn), firstRow: \(firstRow)\n" + lines.joined(separator: "\n")
    }
}

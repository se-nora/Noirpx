import XCTest
@testable import GamePresentation
import SimulationCore

/// The exact picture of the reference pose, in all 16384 bytes. The same pins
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

    private static let right = Pin(firstColumn: 28, firstRow: 8, origin: CellPosition(x: -6, y: -5), rows: [
        "....o...........",
        "...o2o..........",
        "...o21o.........",
        "..o2211o........",
        ".oommmBmo.......",
        "o22222222oo.....",
        "o0111111110o....",
        ".oi00000000o....",
        ".oiiiibbobo.....",
        ".oiiibbbobo.....",
        ".ojbbbbbco......",
        ".ojibbbabo......",
        "ojj333321o...-+-",
        "ojim33211o..o+*+",
        "ohh3m2211ooow-+-",
        ".oo3m3211ocawo..",
        "..o3232122cao...",
        "..o3222222aao...",
        "..o322222moo....",
        ".oFnmmBmmmo.....",
        ".oFffmmmmmo.....",
        ".oFff2221o......",
        ".oFf12212o......",
        ".oFf122121o.....",
        ".off122121o.....",
        ".o31222121o.....",
        ".o12221121o.....",
        "o1oo1111110o....",
        ".o..oo1111o.....",
        "....o11111o.....",
        "....om1nl1o.....",
        "...o1mlnlo......",
        "...omllnloo.....",
        "..ommmnnnnlo....",
        "..ollllllllo....",
        "...oooooooo.....",
    ])
    private static let left = Pin(firstColumn: 24, firstRow: 8, origin: CellPosition(x: -6, y: -5), rows: [
        "...........o....",
        "..........o0o...",
        ".........o22o...",
        "........o2210o..",
        ".......omBmmmoo.",
        ".....oo22222220o",
        "....o2221111000o",
        "....o00000000io.",
        ".....obobbiiiio.",
        ".....obobbbiiio.",
        "......ocbbbbbho.",
        "......obabbbiio.",
        "-+-...o333321iho",
        "+*+o..o33311miho",
        "-+-xooo3321m1hho",
        "..oxcao3321m1oo.",
        "...oca2231121o..",
        "...oaa2222221o..",
        "....oom222221o..",
        ".....ommmBmmnfo.",
        ".....ommmmmFFfo.",
        "......o3222Fffo.",
        "......o31221ffo.",
        ".....o331221Ffo.",
        ".....o321221ffo.",
        ".....o32122211o.",
        ".....o11222112o.",
        "....o2111111oo1o",
        ".....o1111oo..o.",
        ".....o11111o....",
        ".....o1nl1lo....",
        "......onlmmo....",
        ".....oonlmllo...",
        "....onnnnlmmlo..",
        "....ollllllllo..",
        ".....oooooooo...",
    ])
    private static let hatless = Pin(firstColumn: 28, firstRow: 12, origin: CellPosition(x: -6, y: -5), rows: [
        "....oooo........",
        "..oojjjjo.......",
        ".ojjjiiiho......",
        ".oihhhhhho......",
        ".oiiiibbobo.....",
        ".oiiibbbobo.....",
        ".ojbbbbbco......",
        ".ojibbbabo......",
        "ojj333321o...-+-",
        "ojim33211o..o+*+",
        "ohh3m2211ooow-+-",
        ".oo3m3211ocawo..",
        "..o3232122cao...",
        "..o3222222aao...",
        "..o322222moo....",
        ".oFnmmBmmmo.....",
        ".oFffmmmmmo.....",
        ".oFff2221o......",
        ".oFf12212o......",
        ".oFf122121o.....",
        ".off122121o.....",
        ".o31222121o.....",
        ".o12221121o.....",
        "o1oo1111110o....",
        ".o..oo1111o.....",
        "....o11111o.....",
        "....om1nl1o.....",
        "...o1mlnlo......",
        "...omllnloo.....",
        "..ommmnnnnlo....",
        "..ollllllllo....",
        "...oooooooo.....",
    ])
    private static let wandless = Pin(firstColumn: 28, firstRow: 8, origin: CellPosition(x: -6, y: -5), rows: [
        "....o........",
        "...o2o.......",
        "...o21o......",
        "..o2211o.....",
        ".oommmBmo....",
        "o22222222oo..",
        "o0111111110o.",
        ".oi00000000o.",
        ".oiiiibbobo..",
        ".oiiibbbobo..",
        ".ojbbbbbco...",
        ".ojibbbabo...",
        "ojj333321o...",
        "ojim33211o...",
        "ohh3m2211ooo.",
        ".oo3m3211ocao",
        "..o3232122cao",
        "..o3222222aao",
        "..o322222ooo.",
        ".oFnmmBmmmo..",
        ".oFffmmmmmo..",
        ".oFff2221o...",
        ".oFf12212o...",
        ".oFf122121o..",
        ".off122121o..",
        ".o31222121o..",
        ".o12221121o..",
        "o1oo1111110o.",
        ".o..oo1111o..",
        "....o11111o..",
        "....om1nl1o..",
        "...o1mlnlo...",
        "...omllnloo..",
        "..ommmnnnnlo.",
        "..ollllllllo.",
        "...oooooooo..",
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

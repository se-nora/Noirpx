import XCTest
@testable import GamePresentation

/// The raster writes bytes in [r, g, b, a] order, which the Metal HUD texture
/// (`.rgba8Unorm`) samples directly. A red/blue swap here shows HP bars blue.
final class DisplayListRasterColorTests: XCTestCase {
    private func pixel(_ pixels: [UInt8], x: Int, y: Int, width: Int) -> [UInt8] {
        let offset = (y * width + x) * 4
        return Array(pixels[offset..<offset + 4])
    }

    func testFillRectWritesRGBAOrderAndDoesNotSwapRedAndBlue() {
        var list = DisplayList(width: 4, height: 4)
        list.append(.fillRect(rect: DisplayRect(x: 0, y: 0, width: 2, height: 2), color: .rgba(200, 40, 10)))
        let pixels = DisplayListRaster.overlay(list)
        XCTAssertEqual(pixel(pixels, x: 1, y: 1, width: 4), [200, 40, 10, 255])
    }

    func testStrokeRectWritesRGBAOrder() {
        var list = DisplayList(width: 4, height: 4)
        list.append(.strokeRect(rect: DisplayRect(x: 0, y: 0, width: 4, height: 4), color: .rgba(10, 60, 220), lineWidth: 1))
        let pixels = DisplayListRaster.overlay(list)
        XCTAssertEqual(pixel(pixels, x: 0, y: 0, width: 4), [10, 60, 220, 255])
    }

    func testRasterizeBackgroundWritesRGBAOrder() {
        let list = DisplayList(width: 2, height: 2)
        let pixels = DisplayListRaster.rasterize(list, background: .rgba(1, 2, 3, 4))
        XCTAssertEqual(pixel(pixels, x: 1, y: 1, width: 2), [1, 2, 3, 4])
    }

    func testTextUsesRunColorInRGBAOrder() {
        var list = DisplayList(width: 32, height: 16)
        list.append(.text(rect: DisplayRect(x: 0, y: 0, width: 32, height: 16),
                          runs: [DisplayTextRun(text: "H", color: .rgba(250, 0, 5))],
                          baselineFromTop: 10))
        let pixels = DisplayListRaster.overlay(list)
        var lit: [[UInt8]] = []
        for y in 0..<16 {
            for x in 0..<32 where pixels[(y * 32 + x) * 4 + 3] != 0 {
                lit.append(pixel(pixels, x: x, y: y, width: 32))
            }
        }
        XCTAssertFalse(lit.isEmpty, "glyph should light pixels")
        XCTAssertTrue(lit.allSatisfy { $0 == [250, 0, 5, 255] }, "unexpected text colors: \(Set(lit.map { "\($0)" }))")
    }
}

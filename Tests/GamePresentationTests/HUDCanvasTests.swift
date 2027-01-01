import XCTest
@testable import GamePresentation

/// HUD canvas sizing, bitmap font bit layout, scaled and centered text.
final class HUDCanvasTests: XCTestCase {

    // MARK: - HUDCanvas

    func testCanvasUsesIntegerScaleAndCoversDesignHeight() throws {
        // Retina window about 1000 pt tall: drawable 2000 px → 4× → 500 rows.
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 3998, destinationHeight: 2000))
        XCTAssertEqual(canvas.pixelScale, 4)
        XCTAssertEqual(canvas.width, 999)
        XCTAssertEqual(canvas.height, 500)
        XCTAssertEqual(canvas.placement, DisplayRect(x: 1, y: 0, width: 3996, height: 2000))
    }

    func testCanvasNeverShrinksBelowOneDevicePixelPerHUDPixel() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 640, destinationHeight: 360))
        XCTAssertEqual(canvas.pixelScale, 1)
        XCTAssertEqual(canvas.width, 640)
        XCTAssertEqual(canvas.height, 360)
    }

    func testCanvasRejectsEmptyDestination() {
        XCTAssertNil(HUDCanvas(destinationWidth: 0, destinationHeight: 100))
        XCTAssertNil(HUDCanvas(destinationWidth: 100, destinationHeight: 0))
    }

    func testCanvasHeightStaysAtLeastDesignHeightAcrossWindowSizes() throws {
        for height in stride(from: HUDCanvas.designHeight, through: 4000, by: 37) {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: height * 16 / 9, destinationHeight: height))
            XCTAssertGreaterThanOrEqual(canvas.height, HUDCanvas.designHeight, "drawable height \(height)")
            XCTAssertLessThan(canvas.height, HUDCanvas.designHeight * 2, "drawable height \(height)")
        }
    }

    // MARK: - BitmapFont

    func testEveryGlyphUsesOnlyTheFiveRasterizedColumns() {
        for code in 32...126 {
            let ch = Character(UnicodeScalar(UInt8(code)))
            let glyph = BitmapFont.glyph(ch)
            XCTAssertEqual(glyph.count, 7, "glyph \(code)")
            for row in glyph {
                XCTAssertEqual(row & 0x07, 0, "glyph \(code) (\(ch)) has pixels outside bits 7..3")
            }
        }
    }

    func testPrintableGlyphsOtherThanSpaceHaveInk() {
        for code in 33...126 {
            let ch = Character(UnicodeScalar(UInt8(code)))
            XCTAssertTrue(BitmapFont.glyph(ch).contains { $0 != 0 }, "glyph \(code) (\(ch)) is blank")
        }
    }

    func testDegreeSignHasItsOwnGlyph() {
        XCTAssertEqual(BitmapFont.normalize("20°C"), "20°C")
        let glyph = BitmapFont.glyph("°")
        XCTAssertEqual(glyph.count, 7)
        XCTAssertNotEqual(glyph, BitmapFont.glyph("✓"), "not the fallback box")
        XCTAssertTrue(glyph.contains { $0 != 0 })
        XCTAssertTrue(glyph.allSatisfy { $0 & 0x07 == 0 }, "pixels outside bits 7..3")
    }

    func testCheckmarkNormalizesToX() {
        XCTAssertEqual(BitmapFont.normalize("✓"), "x")
    }

    // MARK: - Text rendering

    /// Rows of the raster that contain any opaque pixel.
    private func inkRows(_ pixels: [UInt8], width: Int, height: Int) -> ClosedRange<Int>? {
        var rows: [Int] = []
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] != 0 {
                rows.append(y)
                break
            }
        }
        guard let first = rows.first, let last = rows.last else { return nil }
        return first...last
    }

    func testScaledTextDrawsEachFontPixelAsABlock() throws {
        var list = DisplayList(width: 40, height: 40)
        list.append(.text(rect: DisplayRect(x: 0, y: 0, width: 18, height: 21),
                          runs: [DisplayTextRun(text: "I", scale: 3)],
                          baselineFromTop: (BitmapFont.glyphHeight - 1) * 3))
        let pixels = DisplayListRaster.overlay(list)
        // "I" covers all 7 rows → 21 scaled rows starting at the rect top.
        XCTAssertEqual(inkRows(pixels, width: 40, height: 40), 0...20)
    }

    func testCenteredBaselineKeepsTextInsideItsBox() throws {
        let boxTop = 10
        let boxHeight = 22
        var list = DisplayList(width: 60, height: 60)
        list.append(.text(rect: DisplayRect(x: 0, y: boxTop, width: 60, height: boxHeight),
                          runs: [DisplayTextRun(text: "H")],
                          baselineFromTop: BitmapFont.centeredBaseline(inHeight: boxHeight)))
        let rows = try XCTUnwrap(inkRows(DisplayListRaster.overlay(list), width: 60, height: 60))
        XCTAssertGreaterThanOrEqual(rows.lowerBound, boxTop)
        XCTAssertLessThan(rows.upperBound, boxTop + boxHeight)
        // Centered: equal margins within one pixel.
        let topMargin = rows.lowerBound - boxTop
        let bottomMargin = boxTop + boxHeight - 1 - rows.upperBound
        XCTAssertLessThanOrEqual(abs(topMargin - bottomMargin), 1)
    }
}

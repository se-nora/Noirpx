import SimulationCore
import XCTest
@testable import GamePresentation

/// The raster composites every primitive by straight-alpha source-over and
/// blends each pixel a primitive covers exactly once, so translucent HUD
/// fills dim what lies beneath them instead of drawing opaque.
final class DisplayListRasterBlendTests: XCTestCase {
    private struct Point: Hashable { let x: Int; let y: Int }

    private static let translucentRed = DisplayColor.rgba(255, 0, 0, 128)
    private static let opaqueBackdrop = DisplayColor.rgba(200, 100, 50, 255)

    private func pixel(_ pixels: [UInt8], x: Int, y: Int, width: Int) -> [UInt8] {
        let offset = (y * width + x) * 4
        return Array(pixels[offset..<offset + 4])
    }

    /// Pixels whose bytes differ from `background`.
    private func covered(_ pixels: [UInt8], width: Int, height: Int, background: [UInt8]) -> Set<Point> {
        var points = Set<Point>()
        for y in 0..<height {
            for x in 0..<width where pixel(pixels, x: x, y: y, width: width) != background {
                points.insert(Point(x: x, y: y))
            }
        }
        return points
    }

    /// Canvas pixels of `rect` whose rect-local coordinates satisfy `covers`.
    private func expected(_ rect: DisplayRect, width: Int, height: Int,
                          covers: (Int, Int) -> Bool) -> Set<Point> {
        var points = Set<Point>()
        for ly in 0..<rect.height {
            for lx in 0..<rect.width where covers(lx, ly) {
                let x = rect.x + lx
                let y = rect.y + ly
                if x >= 0, x < width, y >= 0, y < height { points.insert(Point(x: x, y: y)) }
            }
        }
        return points
    }

    /// Quarter-circle corners of radius `r` on a `w`x`h` rect, as specified:
    /// a corner pixel (cx, cy) counted from the corner is covered when
    /// `(r - cx)² + (r - cy)² <= r²`.
    private func roundRectCovers(w: Int, h: Int, r: Int) -> (Int, Int) -> Bool {
        { x, y in
            let cx = x < r ? x : (x >= w - r ? w - 1 - x : nil)
            let cy = y < r ? y : (y >= h - r ? h - 1 - y : nil)
            guard let cx, let cy else { return true }
            return (r - cx) * (r - cx) + (r - cy) * (r - cy) <= r * r
        }
    }

    private func strokeCovers(w: Int, h: Int, lineWidth: Int) -> (Int, Int) -> Bool {
        { x, y in x < lineWidth || x >= w - lineWidth || y < lineWidth || y >= h - lineWidth }
    }

    private func list(_ width: Int, _ height: Int, _ items: [DisplayItem]) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        for item in items { list.append(item) }
        return list
    }

    private func bytes(_ color: DisplayColor) -> [UInt8] { [color.r, color.g, color.b, color.a] }

    // MARK: - Blend values

    func testTranslucentFillOnTransparentKeepsItsStraightAlpha() {
        let pixels = DisplayListRaster.overlay(list(4, 4, [
            .fillRect(rect: DisplayRect(x: 0, y: 0, width: 4, height: 4), color: .rgba(0, 0, 0, 160)),
        ]))
        for y in 0..<4 {
            for x in 0..<4 {
                XCTAssertEqual(pixel(pixels, x: x, y: y, width: 4), [0, 0, 0, 160])
            }
        }
    }

    func testTranslucentFillOverOpaqueDimsTheDestination() {
        // (src * 160 + dst * 95 + 127) / 255 per channel: 200 -> 75, 100 -> 37, 50 -> 19.
        let pixels = DisplayListRaster.rasterize(list(4, 4, [
            .fillRect(rect: DisplayRect(x: 0, y: 0, width: 4, height: 4), color: .rgba(0, 0, 0, 160)),
        ]), background: Self.opaqueBackdrop)
        for y in 0..<4 {
            for x in 0..<4 {
                XCTAssertEqual(pixel(pixels, x: x, y: y, width: 4), [75, 37, 19, 255])
            }
        }
    }

    func testStackedTranslucentFillsGiveStraightAlphaSourceOver() {
        // Over (0,0,0,160): weighted destination 160 * 155 = 24800, denominator
        // 100 * 255 + 24800 = 50300; red 255 * 25500 / 50300 -> 129, blue
        // 100 * 25500 / 50300 -> 51, alpha 100 + 24800 / 255 -> 197.
        let pixels = DisplayListRaster.overlay(list(4, 4, [
            .fillRect(rect: DisplayRect(x: 0, y: 0, width: 4, height: 4), color: .rgba(0, 0, 0, 160)),
            .fillRect(rect: DisplayRect(x: 0, y: 0, width: 4, height: 4), color: .rgba(255, 0, 100, 100)),
        ]))
        XCTAssertEqual(pixel(pixels, x: 2, y: 1, width: 4), [129, 0, 51, 197])
    }

    func testAlphaZeroItemsLeaveTransparentAndOpaqueDestinationsUnchanged() {
        let clear = DisplayColor.rgba(255, 255, 255, 0)
        let rect = DisplayRect(x: 1, y: 1, width: 12, height: 12)
        let items: [DisplayItem] = [
            .fillRect(rect: rect, color: clear),
            .roundRect(rect: rect, color: clear, cornerRadius: 4),
            .strokeRect(rect: rect, color: clear, lineWidth: 2),
            .text(rect: rect, runs: [DisplayTextRun(text: "HUD", color: clear)], baselineFromTop: 9),
            .swatch(rect: rect, material: .empty),
        ]
        for background in [DisplayColor.rgba(0, 0, 0, 0), Self.opaqueBackdrop] {
            let untouched = DisplayListRaster.rasterize(list(16, 16, []), background: background)
            let drawn = DisplayListRaster.rasterize(list(16, 16, items), background: background)
            XCTAssertEqual(drawn, untouched, "alpha 0 changed a pixel over \(bytes(background))")
        }
    }

    // MARK: - Single blend per primitive

    func testTranslucentRoundRectsAndStrokesBlendEachPixelOnce() {
        // Over (200,100,50): (255 * 128 + 200 * 127 + 127) / 255 = 228,
        // (100 * 127 + 127) / 255 = 50, (50 * 127 + 127) / 255 = 25.
        let overOpaque: [UInt8] = [228, 50, 25, 255]
        let shapes: [(String, DisplayRect, (DisplayRect) -> DisplayItem)] = [
            ("round 10x10 r4", DisplayRect(x: 2, y: 2, width: 10, height: 10),
             { .roundRect(rect: $0, color: Self.translucentRed, cornerRadius: 4) }),
            ("round 3x3 r8", DisplayRect(x: 2, y: 2, width: 3, height: 3),
             { .roundRect(rect: $0, color: Self.translucentRed, cornerRadius: 8) }),
            ("round 5x2 r4", DisplayRect(x: 2, y: 2, width: 5, height: 2),
             { .roundRect(rect: $0, color: Self.translucentRed, cornerRadius: 4) }),
            ("stroke 10x10 lw1", DisplayRect(x: 2, y: 2, width: 10, height: 10),
             { .strokeRect(rect: $0, color: Self.translucentRed, lineWidth: 1) }),
            ("stroke 3x3 lw2", DisplayRect(x: 2, y: 2, width: 3, height: 3),
             { .strokeRect(rect: $0, color: Self.translucentRed, lineWidth: 2) }),
            ("stroke 2x6 lw2", DisplayRect(x: 2, y: 2, width: 2, height: 6),
             { .strokeRect(rect: $0, color: Self.translucentRed, lineWidth: 2) }),
            ("stroke 1x1 lw1", DisplayRect(x: 2, y: 2, width: 1, height: 1),
             { .strokeRect(rect: $0, color: Self.translucentRed, lineWidth: 1) }),
        ]
        for (name, rect, make) in shapes {
            let shape = list(16, 16, [make(rect)])
            let transparent = DisplayListRaster.overlay(shape)
            let opaque = DisplayListRaster.rasterize(shape, background: Self.opaqueBackdrop)
            let transparentSet = covered(transparent, width: 16, height: 16, background: [0, 0, 0, 0])
            let opaqueSet = covered(opaque, width: 16, height: 16, background: bytes(Self.opaqueBackdrop))
            XCTAssertFalse(transparentSet.isEmpty, name)
            XCTAssertEqual(transparentSet, opaqueSet, "\(name): coverage differs between backdrops")
            for point in transparentSet {
                XCTAssertTrue(point.x >= rect.x && point.x < rect.x + rect.width
                              && point.y >= rect.y && point.y < rect.y + rect.height,
                              "\(name): drew outside its rect at \(point)")
                XCTAssertEqual(pixel(transparent, x: point.x, y: point.y, width: 16), bytes(Self.translucentRed),
                               "\(name) over transparent at \(point)")
                XCTAssertEqual(pixel(opaque, x: point.x, y: point.y, width: 16), overOpaque,
                               "\(name) over opaque at \(point)")
            }
        }
    }

    func testTranslucentTextBlendsEachGlyphPixelOnceOverAnExistingPixel() {
        func text(_ color: DisplayColor) -> DisplayList {
            list(14, 18, [
                .text(rect: DisplayRect(x: 1, y: 0, width: 12, height: 18),
                      runs: [DisplayTextRun(text: "H", color: color, scale: 2)],
                      baselineFromTop: 16),
            ])
        }
        let glyph = covered(DisplayListRaster.overlay(text(.white)), width: 14, height: 18, background: [0, 0, 0, 0])
        let pixels = DisplayListRaster.rasterize(text(Self.translucentRed), background: Self.opaqueBackdrop)
        XCTAssertFalse(glyph.isEmpty)
        XCTAssertEqual(covered(pixels, width: 14, height: 18, background: bytes(Self.opaqueBackdrop)), glyph)
        for point in glyph {
            XCTAssertEqual(pixel(pixels, x: point.x, y: point.y, width: 14), [228, 50, 25, 255], "at \(point)")
        }
    }

    /// The erase brush swatch is a fill of (255,255,255,60); material
    /// swatches are either opaque or, for `.empty`, clear.
    func testTranslucentSwatchBlendsOnceOverAnExistingPixel() {
        let swatch = DisplayItem.fillRect(rect: DisplayRect(x: 2, y: 2, width: 4, height: 4),
                                          color: .rgba(255, 255, 255, 60))
        // (255 * 60 + dst * 195 + 127) / 255 per channel.
        let opaque = DisplayListRaster.rasterize(list(8, 8, [swatch]), background: Self.opaqueBackdrop)
        XCTAssertEqual(pixel(opaque, x: 3, y: 3, width: 8), [213, 136, 98, 255])
        // Over a (0,0,0,190) panel on the transparent canvas.
        let panel = DisplayListRaster.overlay(list(8, 8, [
            .fillRect(rect: DisplayRect(x: 0, y: 0, width: 8, height: 8), color: .rgba(0, 0, 0, 190)),
            swatch,
        ]))
        XCTAssertEqual(pixel(panel, x: 3, y: 3, width: 8), [75, 75, 75, 205])
        XCTAssertEqual(pixel(panel, x: 1, y: 3, width: 8), [0, 0, 0, 190])
    }

    // MARK: - Degenerate sizes

    func testZeroOrNegativeSizesDrawNothing() {
        let sizes = [(0, 6), (6, 0), (0, 0), (-3, 6), (6, -3), (-3, -3)]
        for (w, h) in sizes {
            let rect = DisplayRect(x: 6, y: 6, width: w, height: h)
            for color in [DisplayColor.white, Self.translucentRed] {
                let shapes: [(String, DisplayItem)] = [
                    ("fill", .fillRect(rect: rect, color: color)),
                    ("stroke", .strokeRect(rect: rect, color: color, lineWidth: 2)),
                    ("round", .roundRect(rect: rect, color: color, cornerRadius: 4)),
                ]
                for (name, shape) in shapes {
                    let pixels = DisplayListRaster.overlay(list(16, 16, [shape]))
                    XCTAssertEqual(covered(pixels, width: 16, height: 16, background: [0, 0, 0, 0]), [],
                                   "\(name) \(w)x\(h) alpha \(color.a)")
                }
            }
        }
    }

    // MARK: - Opaque coverage

    func testOpaqueRoundRectsMatchTheQuarterCirclePredicate() {
        for radius in [2, 4, 6, 8, 16] {
            let rect = DisplayRect(x: 3, y: 2, width: 2 * radius + 5, height: 2 * radius + 3)
            let width = rect.width + 6
            let height = rect.height + 4
            let pixels = DisplayListRaster.overlay(list(width, height, [
                .roundRect(rect: rect, color: .white, cornerRadius: radius),
            ]))
            XCTAssertEqual(covered(pixels, width: width, height: height, background: [0, 0, 0, 0]),
                           expected(rect, width: width, height: height,
                                    covers: roundRectCovers(w: rect.width, h: rect.height, r: radius)),
                           "radius \(radius)")
        }
    }

    func testOpaqueStrokesCoverTheirBandsOnly() {
        for lineWidth in [1, 2] {
            let rect = DisplayRect(x: 2, y: 3, width: 9, height: 7)
            let pixels = DisplayListRaster.overlay(list(16, 16, [
                .strokeRect(rect: rect, color: .white, lineWidth: lineWidth),
            ]))
            XCTAssertEqual(covered(pixels, width: 16, height: 16, background: [0, 0, 0, 0]),
                           expected(rect, width: 16, height: 16,
                                    covers: strokeCovers(w: rect.width, h: rect.height, lineWidth: lineWidth)),
                           "line width \(lineWidth)")
        }
    }

    func testOpaqueTextRunLightsThePinnedGlyphRows() {
        // 'H' at scale 2, baseline 16: glyph top 16 - 7 * 2 = 2, each font
        // row two pixels tall; row 0 is `#...#`, row 3 is `#####`.
        let pixels = DisplayListRaster.overlay(list(14, 18, [
            .text(rect: DisplayRect(x: 1, y: 0, width: 12, height: 18),
                  runs: [DisplayTextRun(text: "H", color: .rgba(250, 0, 5), scale: 2)],
                  baselineFromTop: 16),
        ]))
        func row(_ y: Int) -> String {
            String((0..<14).map { pixels[(y * 14 + $0) * 4 + 3] == 255 ? "#" : "." })
        }
        XCTAssertEqual(row(1), "..............")
        XCTAssertEqual(row(2), ".##......##...")
        XCTAssertEqual(row(3), ".##......##...")
        XCTAssertEqual(row(8), ".##########...")
        XCTAssertEqual(row(9), ".##########...")
        XCTAssertEqual(row(15), ".##......##...")
        XCTAssertEqual(row(16), "..............")
        XCTAssertEqual(pixel(pixels, x: 1, y: 8, width: 14), [250, 0, 5, 255])
    }

    // MARK: - Clipping

    func testClipStackLimitsDrawingToTheIntersection() {
        let pixels = DisplayListRaster.overlay(list(16, 16, [
            .clip(rect: DisplayRect(x: 2, y: 3, width: 8, height: 8)),
            .clip(rect: DisplayRect(x: 4, y: 0, width: 10, height: 6)),
            .fillRect(rect: DisplayRect(x: 0, y: 0, width: 16, height: 16), color: Self.translucentRed),
            .clip(rect: nil),
            .clip(rect: nil),
            .fillRect(rect: DisplayRect(x: 12, y: 12, width: 2, height: 2), color: .white),
        ]))
        var expectedSet = expected(DisplayRect(x: 4, y: 3, width: 6, height: 3), width: 16, height: 16) { _, _ in true }
        expectedSet.formUnion(expected(DisplayRect(x: 12, y: 12, width: 2, height: 2), width: 16, height: 16) { _, _ in true })
        XCTAssertEqual(covered(pixels, width: 16, height: 16, background: [0, 0, 0, 0]), expectedSet)
        XCTAssertEqual(pixel(pixels, x: 4, y: 3, width: 16), bytes(Self.translucentRed))
    }

    func testTranslucentOutlineAndRoundRectUnderAClipBlendOnce() {
        let rect = DisplayRect(x: 2, y: 2, width: 10, height: 10)
        let clip = DisplayRect(x: 4, y: 0, width: 6, height: 9)
        let shapes: [(String, DisplayItem, (Int, Int) -> Bool)] = [
            ("outline", .strokeRect(rect: rect, color: Self.translucentRed, lineWidth: 2),
             strokeCovers(w: 10, h: 10, lineWidth: 2)),
            ("round rect", .roundRect(rect: rect, color: Self.translucentRed, cornerRadius: 4),
             roundRectCovers(w: 10, h: 10, r: 4)),
        ]
        for (name, shape, covers) in shapes {
            let clipped = list(16, 16, [.clip(rect: clip), shape, .clip(rect: nil)])
            let inside = expected(rect, width: 16, height: 16, covers: covers)
                .filter { clip.contains(x: $0.x, y: $0.y) }
            XCTAssertFalse(inside.isEmpty, name)
            let transparent = DisplayListRaster.overlay(clipped)
            let opaque = DisplayListRaster.rasterize(clipped, background: Self.opaqueBackdrop)
            XCTAssertEqual(covered(transparent, width: 16, height: 16, background: [0, 0, 0, 0]), inside, name)
            XCTAssertEqual(covered(opaque, width: 16, height: 16, background: bytes(Self.opaqueBackdrop)),
                           inside, name)
            for point in inside {
                XCTAssertEqual(pixel(transparent, x: point.x, y: point.y, width: 16), [255, 0, 0, 128],
                               "\(name) over transparent at \(point)")
                XCTAssertEqual(pixel(opaque, x: point.x, y: point.y, width: 16), [228, 50, 25, 255],
                               "\(name) over opaque at \(point)")
            }
        }
    }

    func testRoundRectRadiusIsClampedToHalfTheRect() {
        // The loading bar's 6-pixel radius on a fill narrower than 12 pixels.
        let rect = DisplayRect(x: 4, y: 2, width: 5, height: 12)
        let pixels = DisplayListRaster.overlay(list(16, 16, [
            .roundRect(rect: rect, color: .white, cornerRadius: 6),
        ]))
        let mask = ["..#..", ".###."] + Array(repeating: "#####", count: 8) + [".###.", "..#.."]
        let expectedSet = expected(rect, width: 16, height: 16) { x, y in
            Array(mask[y])[x] == "#"
        }
        XCTAssertEqual(covered(pixels, width: 16, height: 16, background: [0, 0, 0, 0]), expectedSet)
    }

    func testNegativeOriginIsIntersectedWithTheCanvas() {
        let fill = DisplayListRaster.overlay(list(16, 16, [
            .fillRect(rect: DisplayRect(x: -3, y: -2, width: 10, height: 6), color: .white),
        ]))
        XCTAssertEqual(covered(fill, width: 16, height: 16, background: [0, 0, 0, 0]),
                       expected(DisplayRect(x: 0, y: 0, width: 7, height: 4), width: 16, height: 16) { _, _ in true })

        let strokeRect = DisplayRect(x: -3, y: 1, width: 8, height: 6)
        let stroke = DisplayListRaster.overlay(list(16, 16, [
            .strokeRect(rect: strokeRect, color: .white, lineWidth: 1),
        ]))
        XCTAssertEqual(covered(stroke, width: 16, height: 16, background: [0, 0, 0, 0]),
                       expected(strokeRect, width: 16, height: 16,
                                covers: strokeCovers(w: 8, h: 6, lineWidth: 1)))

        let roundRect = DisplayRect(x: -3, y: 1, width: 10, height: 6)
        let round = DisplayListRaster.overlay(list(16, 16, [
            .roundRect(rect: roundRect, color: .white, cornerRadius: 2),
        ]))
        XCTAssertEqual(covered(round, width: 16, height: 16, background: [0, 0, 0, 0]),
                       expected(roundRect, width: 16, height: 16,
                                covers: roundRectCovers(w: 10, h: 6, r: 2)))
    }
}

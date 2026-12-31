import XCTest
import GamePresentation
import SimulationCore

final class FixtureViewportTests: XCTestCase {

    /// A 1920×1080 drawable shows about one Noita screen: 427×240 cells at
    /// about 4.5 pixels per cell.
    func testDefaultViewAtFullHD() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1920, drawableHeight: 1080))
        XCTAssertEqual(viewport.columns, 427)
        XCTAssertEqual(viewport.rows, 240)
        XCTAssertEqual(viewport.scale, 4.4965, accuracy: 0.001)
    }

    /// The axis that sets the scale is exactly the drawable's, so a whole-pixel
    /// HUD canvas over the view is not one pixel short.
    func testViewFillsTheDrawableAlongTheLimitingAxis() throws {
        for longEdge in 600...4000 {
            for shortEdge in [longEdge * 9 / 16, longEdge * 5 / 8, longEdge * 3 / 4] {
                for (width, height) in [(longEdge, shortEdge), (shortEdge, longEdge)] {
                    let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: Double(width),
                                                                 drawableHeight: Double(height)))
                    XCTAssertTrue(viewport.width == Double(width) || viewport.height == Double(height),
                                  "\(width)x\(height): view \(viewport.width)x\(viewport.height)")
                    XCTAssertLessThanOrEqual(viewport.width, Double(width))
                    XCTAssertLessThanOrEqual(viewport.height, Double(height))
                }
            }
        }
        for (width, height) in [(1920.0, 1080.0), (3840.0, 2160.0)] {
            let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: width, drawableHeight: height))
            XCTAssertEqual(viewport.width, width)
        }
    }

    /// Retina drawable (854×480) → 427×240 cells at scale 2.0.
    func testRetinaScale() {
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 854,
            drawableHeight: 480,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        XCTAssertEqual(viewport.columns, FixtureViewport.longEdgeCells, "columns should be longEdgeCells")
        XCTAssertEqual(viewport.rows, 240)
        XCTAssertEqual(viewport.width, 854)
        XCTAssertEqual(viewport.height, 480)
        XCTAssertEqual(viewport.scale, 2.0, accuracy: 0.001)
    }

    /// Non-Retina drawable (427×240) → 427×240 cells at scale 1.0.
    func testNonRetinaScale() {
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 427,
            drawableHeight: 240,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        XCTAssertEqual(viewport.columns, FixtureViewport.longEdgeCells)
        XCTAssertEqual(viewport.rows, 240)
        XCTAssertEqual(viewport.width, 427)
        XCTAssertEqual(viewport.height, 240)
        XCTAssertEqual(viewport.scale, 1.0, accuracy: 0.001)
    }

    /// Fractional scale (641×360) → ~1.5×.
    func testFractionalScale() {
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 641,
            drawableHeight: 360,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        XCTAssertEqual(viewport.columns, FixtureViewport.longEdgeCells)
        XCTAssertEqual(viewport.rows, 240)
        XCTAssertEqual(viewport.x, 0.25, accuracy: 1e-9)
        XCTAssertEqual(viewport.scale, 1.5, accuracy: 0.001)
    }

    /// longEdgeCells capped: drawable smaller than long edge → still longEdgeCells columns.
    func testSmallDrawableKeepsLongEdgeCells() {
        let viewport = try! XCTUnwrap(FixtureViewport(
            drawableWidth: 100,
            drawableHeight: 100,
            center: .init(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        XCTAssertEqual(viewport.columns, FixtureViewport.longEdgeCells)
        XCTAssertEqual(viewport.rows, FixtureViewport.longEdgeCells)
        XCTAssertEqual(viewport.scale, 100.0 / Double(FixtureViewport.longEdgeCells), accuracy: 0.001)
    }

    // MARK: - Safe-area insets

    private typealias Insets = FixtureViewport.Insets
    private typealias CellRange = FixtureViewport.CellRange

    /// 512×512 cave world.
    private static let caveBounds = CellRange(x: 0...511, y: 0...511)
    /// 100×100 world for the small hand-computed cases.
    private static let smallBounds = CellRange(x: 0...99, y: 0...99)

    /// What the comparisons look at: placement, cell grid, clamped center and
    /// the visible cell rectangle (written out, not via the code under test).
    private struct Placement: Equatable {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
        let columns: Int
        let rows: Int
        let center: CellPosition
        let visibleCellRange: CellRange

        init(x: Double, y: Double, width: Double, height: Double, columns: Int, rows: Int, center: CellPosition) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.columns = columns
            self.rows = rows
            self.center = center
            self.visibleCellRange = CellRange(
                x: (center.x - columns / 2)...(center.x + columns - 1 - columns / 2),
                y: (center.y + rows / 2 - rows)...(center.y + rows / 2 - 1)
            )
        }

        init(_ viewport: FixtureViewport) {
            self.init(x: viewport.x, y: viewport.y, width: viewport.width, height: viewport.height,
                      columns: viewport.columns, rows: viewport.rows, center: viewport.center)
        }
    }

    /// The world-bounds clamp without safe-area insets, copied from the
    /// initializer as it stood before insets existed.
    private func referencePlacement(drawableWidth: Double, drawableHeight: Double, center: CellPosition,
                                    longEdgeCells: Int, worldBounds: CellRange?) -> Placement? {
        guard drawableWidth.isFinite, drawableHeight.isFinite,
              drawableWidth > 0, drawableHeight > 0,
              (1...FixtureViewport.longEdgeCells).contains(longEdgeCells) else { return nil }

        let longEdge = max(drawableWidth, drawableHeight)
        let shortEdgeCells = max(1, Int((min(drawableWidth, drawableHeight) / longEdge
                                         * Double(longEdgeCells)).rounded()))
        let columns = drawableWidth >= drawableHeight ? longEdgeCells : shortEdgeCells
        let rows = drawableHeight >= drawableWidth ? longEdgeCells : shortEdgeCells
        let scale = min(drawableWidth / Double(columns), drawableHeight / Double(rows))
        let width = drawableWidth / Double(columns) == scale ? drawableWidth : Double(columns) * scale
        let height = drawableHeight / Double(rows) == scale ? drawableHeight : Double(rows) * scale
        guard width > 0, height > 0 else { return nil }
        let x = (drawableWidth - width) / 2
        let y = (drawableHeight - height) / 2

        let finalCenter: CellPosition
        if let bounds = worldBounds {
            let halfW = columns / 2
            let halfH = rows - rows / 2
            let maxVisibleOffsetX = columns - 1 - columns / 2
            let minCenterX = bounds.x.lowerBound + halfW
            let maxCenterX = bounds.x.upperBound - maxVisibleOffsetX
            let minCenterY = bounds.y.lowerBound + halfH
            let maxCenterY = bounds.y.upperBound - (rows / 2) + 1

            let clampedX: Int
            let clampedY: Int
            if minCenterX <= maxCenterX {
                clampedX = min(max(center.x, minCenterX), maxCenterX)
            } else {
                clampedX = bounds.x.lowerBound + (bounds.x.upperBound - bounds.x.lowerBound) / 2
            }
            if minCenterY <= maxCenterY {
                clampedY = min(max(center.y, minCenterY), maxCenterY)
            } else {
                clampedY = bounds.y.lowerBound + (bounds.y.upperBound - bounds.y.lowerBound) / 2
            }

            guard Simulation.coordinateBounds.contains(clampedX),
                  Simulation.coordinateBounds.contains(clampedY) else { return nil }
            finalCenter = CellPosition(x: clampedX, y: clampedY)
        } else {
            guard Simulation.coordinateBounds.contains(center.x),
                  Simulation.coordinateBounds.contains(center.y) else { return nil }
            finalCenter = center
        }
        return Placement(x: x, y: y, width: width, height: height, columns: columns, rows: rows, center: finalCenter)
    }

    private static let gridDrawables: [(width: Double, height: Double)] = [
        (1018, 574), (2560, 1600), (100, 53), (100, 47), (640, 360), (1159, 697),
        (574, 1018), (100, 100), (1, 1), (333.3, 777.7), (2532, 1170)
    ]

    private static let gridBounds: [CellRange?] = [
        nil,
        caveBounds,
        smallBounds,
        CellRange(x: -512...511, y: -256...255),
        CellRange(x: -25...24, y: -15...14),
        CellRange(x: 0...16383, y: -32768...(-1)),
        CellRange(x: -7...4, y: 0...2),
        CellRange(x: 3...3, y: 7...7),
        CellRange(x: -300...300, y: 5...1000)
    ]

    private static func gridCenters(for bounds: CellRange?) -> [CellPosition] {
        var centers = [CellPosition(x: 0, y: 0),
                       CellPosition(x: -10_000, y: 10_000),
                       CellPosition(x: 10_000, y: -10_000),
                       CellPosition(x: 1_000_001, y: 0)]
        if let bounds {
            let midX = bounds.x.lowerBound + (bounds.x.upperBound - bounds.x.lowerBound) / 2
            let midY = bounds.y.lowerBound + (bounds.y.upperBound - bounds.y.lowerBound) / 2
            centers += [CellPosition(x: bounds.x.lowerBound, y: bounds.y.lowerBound),
                        CellPosition(x: bounds.x.upperBound, y: bounds.y.upperBound),
                        CellPosition(x: bounds.x.lowerBound - 1, y: bounds.y.upperBound + 1),
                        CellPosition(x: midX, y: midY)]
        }
        return centers
    }

    func testZeroInsetMatchesReferenceClamp() {
        var compared = 0
        for drawable in Self.gridDrawables {
            for longEdgeCells in [1, 10, 287, FixtureViewport.longEdgeCells] {
                for bounds in Self.gridBounds {
                    for center in Self.gridCenters(for: bounds) {
                        let reference = referencePlacement(drawableWidth: drawable.width,
                                                           drawableHeight: drawable.height,
                                                           center: center, longEdgeCells: longEdgeCells,
                                                           worldBounds: bounds)
                        let implicitZero = FixtureViewport(drawableWidth: drawable.width,
                                                           drawableHeight: drawable.height,
                                                           center: center, longEdgeCells: longEdgeCells,
                                                           worldBounds: bounds)
                        let explicitZero = FixtureViewport(drawableWidth: drawable.width,
                                                           drawableHeight: drawable.height,
                                                           center: center, longEdgeCells: longEdgeCells,
                                                           worldBounds: bounds, safeAreaInsets: .zero)
                        let context = "\(drawable) long edge \(longEdgeCells) bounds \(String(describing: bounds)) center \(center)"
                        XCTAssertEqual(implicitZero.map { Placement($0) }, reference, context)
                        XCTAssertEqual(explicitZero.map { Placement($0) }, reference, context)
                        if reference != nil { compared += 1 }
                    }
                }
            }
        }
        XCTAssertGreaterThan(compared, 1000)
    }

    /// 100×53 at long edge 10 is 10×5 cells at scale 10 with a 1.5 px
    /// letterbox above and below: an inset inside that margin hides no cell.
    func testInsetWithinLetterboxMarginChangesNothing() throws {
        for center in [CellPosition(x: 50, y: 10_000), CellPosition(x: 50, y: -10_000)] {
            let reference = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53, center: center,
                                                          longEdgeCells: 10, worldBounds: Self.smallBounds))
            let inset = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53, center: center,
                                                      longEdgeCells: 10, worldBounds: Self.smallBounds,
                                                      safeAreaInsets: Insets(top: 1.0, bottom: 1.5)))
            XCTAssertEqual(reference.y, 1.5)
            XCTAssertEqual(Placement(inset), Placement(reference))
        }
    }

    /// 2560×1600 at 427: 427×267 cells, scale 1600 / 267 ≈ 5.9925, no
    /// vertical letterbox. A 56 px title bar hides 56 / 5.9925 ≈ 9.35 → 10 rows.
    func testTopInsetExtendsViewAboveWorld() throws {
        let center = CellPosition(x: 255, y: 10_000)
        let reference = try XCTUnwrap(FixtureViewport(drawableWidth: 2560, drawableHeight: 1600, center: center,
                                                      worldBounds: Self.caveBounds))
        let inset = try XCTUnwrap(FixtureViewport(drawableWidth: 2560, drawableHeight: 1600, center: center,
                                                  worldBounds: Self.caveBounds,
                                                  safeAreaInsets: Insets(top: 56)))
        XCTAssertEqual(inset.rows, 267)
        XCTAssertEqual(reference.center.y, 379)
        XCTAssertEqual(reference.visibleCellRange.y, 245...511)
        XCTAssertEqual(inset.center.y, 389)
        XCTAssertEqual(inset.visibleCellRange.y, 255...521)
        XCTAssertEqual(inset.center.x, reference.center.x)

        // The top world row starts at pixel y + 10 * scale ≈ 59.925, below the bar.
        XCTAssertEqual(inset.scale, 5.99251, accuracy: 1e-5)
        let topWorldRowPixel = inset.y + 10 * inset.scale
        XCTAssertEqual(topWorldRowPixel, 59.925, accuracy: 0.01)
        XCTAssertEqual(inset.cell(atX: 1280, y: topWorldRowPixel + 0.5 * inset.scale)?.y, 511)
        XCTAssertEqual(inset.cell(atX: 1280, y: topWorldRowPixel - 0.5 * inset.scale)?.y, 512)
    }

    /// 854×480 at 427 is scale 2.0 with no letterbox: 56 / 2 is exactly 28,
    /// and floating-point noise must not round it to 29.
    func testExactMultipleInsetIsDeterministic() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 854, drawableHeight: 480,
                                                     center: CellPosition(x: 255, y: 10_000),
                                                     worldBounds: Self.caveBounds,
                                                     safeAreaInsets: Insets(top: 56)))
        let reference = try XCTUnwrap(FixtureViewport(drawableWidth: 854, drawableHeight: 480,
                                                      center: CellPosition(x: 255, y: 10_000),
                                                      worldBounds: Self.caveBounds))
        XCTAssertEqual(viewport.y, 0)
        XCTAssertEqual(viewport.scale, 2.0)
        XCTAssertEqual(viewport.center.y - reference.center.y, 28)
        XCTAssertEqual(viewport.visibleCellRange.y.upperBound, Self.caveBounds.y.upperBound + 28)
    }

    func testTopInsetPixelRowMapsToTopWorldRow() throws {
        let cases: [(width: Double, height: Double, longEdgeCells: Int, top: Double, bounds: CellRange, cells: Int)] = [
            (854, 480, FixtureViewport.longEdgeCells, 56, Self.caveBounds, 28),
            (100, 53, 10, 20, Self.smallBounds, 2)
        ]
        for testCase in cases {
            let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: testCase.width, drawableHeight: testCase.height,
                                                         center: CellPosition(x: 50, y: 10_000),
                                                         longEdgeCells: testCase.longEdgeCells,
                                                         worldBounds: testCase.bounds,
                                                         safeAreaInsets: Insets(top: testCase.top)))
            let firstWorldRow = viewport.y + Double(testCase.cells) * viewport.scale
            let probeX = viewport.x + viewport.width / 2
            XCTAssertEqual(viewport.cell(atX: probeX, y: firstWorldRow + 0.5)?.y, testCase.bounds.y.upperBound,
                           "\(testCase)")
            XCTAssertEqual(viewport.cell(atX: probeX, y: firstWorldRow - 0.5)?.y, testCase.bounds.y.upperBound + 1,
                           "\(testCase)")
        }
        // 854×480: pixel 56.5 is the top world row, 55.5 the band above it.
        let retina = try XCTUnwrap(FixtureViewport(drawableWidth: 854, drawableHeight: 480,
                                                   center: CellPosition(x: 255, y: 10_000),
                                                   worldBounds: Self.caveBounds,
                                                   safeAreaInsets: Insets(top: 56)))
        XCTAssertEqual(retina.cell(atX: 427, y: 56.5)?.y, 511)
        XCTAssertEqual(retina.cell(atX: 427, y: 55.5)?.y, 512)
        // 100×53: pixel 26.5 is the middle of the top world row.
        let small = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53,
                                                  center: CellPosition(x: 50, y: 10_000), longEdgeCells: 10,
                                                  worldBounds: Self.smallBounds,
                                                  safeAreaInsets: Insets(top: 20)))
        XCTAssertEqual(small.center.y, 100)
        XCTAssertEqual(small.visibleCellRange.y, 97...101)
        XCTAssertEqual(small.cell(atX: 50, y: 26.5)?.y, 99)
    }

    /// 100×53 at long edge 10: scale 10, letterbox 1.5. Insets of 1.5, 1.6,
    /// 11.5 and 20 px hide 0, 1, 1 and 2 rows; the zero-inset top center is 98.
    func testInsetCellsRoundUpAcrossFractionalScale() throws {
        for (top, expectedCenterY) in [(1.5, 98), (1.6, 99), (11.5, 99), (11.6, 100), (20.0, 100)] {
            let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53,
                                                         center: CellPosition(x: 50, y: 10_000), longEdgeCells: 10,
                                                         worldBounds: Self.smallBounds,
                                                         safeAreaInsets: Insets(top: top)))
            XCTAssertEqual(viewport.center.y, expectedCenterY, "top inset \(top)")
        }
    }

    func testFarFromEdgeIgnoresInset() throws {
        let bounds = CellRange(x: -4096...4095, y: -4096...4095)
        for (width, height) in [(2560.0, 1600.0), (854.0, 480.0), (1170.0, 2532.0)] {
            let reference = try XCTUnwrap(FixtureViewport(drawableWidth: width, drawableHeight: height,
                                                          center: CellPosition(x: 17, y: -23), worldBounds: bounds))
            let inset = try XCTUnwrap(FixtureViewport(drawableWidth: width, drawableHeight: height,
                                                      center: CellPosition(x: 17, y: -23), worldBounds: bounds,
                                                      safeAreaInsets: Insets(top: 56, left: 44, bottom: 34, right: 44)))
            XCTAssertEqual(inset.center, reference.center)
            XCTAssertEqual(inset.visibleCellRange, reference.visibleCellRange)
        }
    }

    func testInsetsOnAllEdgesWidenClampOutward() throws {
        // 100×53 at long edge 10: scale 10, no horizontal letterbox, 1.5 px
        // vertical letterbox. Top 20 → 2, bottom 20 → 2, left 25 → 3, right 10 → 1.
        let insets = Insets(top: 20, left: 25, bottom: 20, right: 10)
        let lowCorner = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53,
                                                      center: CellPosition(x: -10_000, y: -10_000), longEdgeCells: 10,
                                                      worldBounds: Self.smallBounds, safeAreaInsets: insets))
        // Zero-inset limits: x 5...95, y 3...98.
        XCTAssertEqual(lowCorner.center, CellPosition(x: 5 - 3, y: 3 - 2))
        XCTAssertEqual(lowCorner.visibleCellRange, CellRange(x: -3...6, y: -2...2))
        let highCorner = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53,
                                                       center: CellPosition(x: 10_000, y: 10_000), longEdgeCells: 10,
                                                       worldBounds: Self.smallBounds, safeAreaInsets: insets))
        XCTAssertEqual(highCorner.center, CellPosition(x: 95 + 1, y: 98 + 2))
        XCTAssertEqual(highCorner.visibleCellRange, CellRange(x: 91...100, y: 97...101))

        // 100×47 at long edge 10: scale 9.4, letterbox x = 3. Left 13 →
        // (13 − 3) / 9.4 ≈ 1.06 → 2 columns.
        let reference = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 47,
                                                      center: CellPosition(x: -10_000, y: 50), longEdgeCells: 10,
                                                      worldBounds: Self.smallBounds))
        let letterboxed = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 47,
                                                        center: CellPosition(x: -10_000, y: 50), longEdgeCells: 10,
                                                        worldBounds: Self.smallBounds,
                                                        safeAreaInsets: Insets(left: 13)))
        XCTAssertEqual(letterboxed.x, 3, accuracy: 1e-9)
        XCTAssertEqual(letterboxed.scale, 9.4, accuracy: 1e-9)
        XCTAssertEqual(reference.center.x, 5)
        XCTAssertEqual(letterboxed.center.x, 3)
        XCTAssertEqual(letterboxed.center.y, reference.center.y)
    }

    func testWorldSmallerThanViewStaysCenteredUnderInset() throws {
        let insets = Insets(top: 20, left: 20, bottom: 20, right: 20)
        // Both axes smaller than the 10×5 view.
        let tiny = CellRange(x: -2...2, y: -1...1)
        for center in [CellPosition(x: -10_000, y: -10_000), CellPosition(x: 10_000, y: 10_000)] {
            let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53, center: center,
                                                         longEdgeCells: 10, worldBounds: tiny,
                                                         safeAreaInsets: insets))
            XCTAssertEqual(viewport.center, CellPosition(x: 0, y: 0))
        }
        // Only y smaller than the view: y stays centered, x still widens.
        let wide = CellRange(x: 0...99, y: -1...1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53,
                                                     center: CellPosition(x: -10_000, y: 10_000),
                                                     longEdgeCells: 10, worldBounds: wide,
                                                     safeAreaInsets: insets))
        XCTAssertEqual(viewport.center, CellPosition(x: 5 - 2, y: 0))
    }

    func testLargeInsetIsCappedAndDoesNotTrap() throws {
        // 100×53 at long edge 10: 10×5 cells. Caps are rows − 1 = 4 and columns − 1 = 9.
        for top in [1e300, 53, Double.greatestFiniteMagnitude] {
            let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53,
                                                         center: CellPosition(x: 50, y: 10_000), longEdgeCells: 10,
                                                         worldBounds: Self.smallBounds,
                                                         safeAreaInsets: Insets(top: top)))
            XCTAssertEqual(viewport.center.y, 98 + 4, "top inset \(top)")
            XCTAssertEqual(viewport.visibleCellRange.y.lowerBound, Self.smallBounds.y.upperBound,
                           "exactly one world row stays visible under top inset \(top)")
        }
        let everyEdge = Insets(top: 1e300, left: 1e300, bottom: 1e300, right: 1e300)
        let low = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53,
                                                center: CellPosition(x: -10_000, y: -10_000), longEdgeCells: 10,
                                                worldBounds: Self.smallBounds, safeAreaInsets: everyEdge))
        XCTAssertEqual(low.visibleCellRange.x.upperBound, Self.smallBounds.x.lowerBound)
        XCTAssertEqual(low.visibleCellRange.y.upperBound, Self.smallBounds.y.lowerBound)
        let high = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53,
                                                 center: CellPosition(x: 10_000, y: 10_000), longEdgeCells: 10,
                                                 worldBounds: Self.smallBounds, safeAreaInsets: everyEdge))
        XCTAssertEqual(high.visibleCellRange.x.lowerBound, Self.smallBounds.x.upperBound)
        XCTAssertEqual(high.visibleCellRange.y.lowerBound, Self.smallBounds.y.upperBound)

        // Scale below 1 (100 px for 427 cells): the quotient overflows to
        // infinity and is still capped.
        let dense = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 100,
                                                  center: CellPosition(x: 255, y: 10_000),
                                                  worldBounds: Self.caveBounds,
                                                  safeAreaInsets: Insets(top: .greatestFiniteMagnitude)))
        XCTAssertEqual(dense.visibleCellRange.y.lowerBound, Self.caveBounds.y.upperBound)
    }

    func testNegativeOrNonFiniteInsetIsRejected() {
        let edges: [(String, (Double) -> Insets)] = [
            ("top", { Insets(top: $0) }),
            ("left", { Insets(left: $0) }),
            ("bottom", { Insets(bottom: $0) }),
            ("right", { Insets(right: $0) })
        ]
        for (edge, makeInsets) in edges {
            for value in [-1, Double.nan, .infinity, -.infinity] {
                for bounds in [nil, Self.caveBounds] {
                    XCTAssertNil(FixtureViewport(drawableWidth: 854, drawableHeight: 480,
                                                 worldBounds: bounds, safeAreaInsets: makeInsets(value)),
                                 "\(edge) inset \(value) bounds \(String(describing: bounds))")
                }
            }
        }
    }

    func testVisibleWorldCellsUnderInsetAreSubsetOfZeroInsetView() {
        let insetsList = [
            Insets(top: 56),
            Insets(top: 20, left: 13, bottom: 7, right: 30),
            Insets(top: 1e300, left: 1e300, bottom: 1e300, right: 1e300)
        ]
        var compared = 0
        for drawable in Self.gridDrawables {
            for longEdgeCells in [10, 287, FixtureViewport.longEdgeCells] {
                for case let bounds? in Self.gridBounds {
                    for center in Self.gridCenters(for: bounds) {
                        guard let zero = FixtureViewport(drawableWidth: drawable.width,
                                                         drawableHeight: drawable.height,
                                                         center: center, longEdgeCells: longEdgeCells,
                                                         worldBounds: bounds) else { continue }
                        for insets in insetsList {
                            let context = "\(drawable) long edge \(longEdgeCells) bounds \(bounds) center \(center) insets \(insets)"
                            guard let inset = FixtureViewport(drawableWidth: drawable.width,
                                                              drawableHeight: drawable.height,
                                                              center: center, longEdgeCells: longEdgeCells,
                                                              worldBounds: bounds, safeAreaInsets: insets) else {
                                XCTFail("nil viewport: \(context)")
                                continue
                            }
                            let shown = inset.visibleCellRange
                            let lowerX = max(shown.x.lowerBound, bounds.x.lowerBound)
                            let upperX = min(shown.x.upperBound, bounds.x.upperBound)
                            let lowerY = max(shown.y.lowerBound, bounds.y.lowerBound)
                            let upperY = min(shown.y.upperBound, bounds.y.upperBound)
                            XCTAssertTrue(lowerX <= upperX && lowerY <= upperY,
                                          "some world cell stays visible: \(context)")
                            guard lowerX <= upperX, lowerY <= upperY else { continue }
                            let reference = zero.visibleCellRange
                            XCTAssertTrue(reference.x.contains(lowerX) && reference.x.contains(upperX)
                                          && reference.y.contains(lowerY) && reference.y.contains(upperY),
                                          "world cells \(lowerX)...\(upperX), \(lowerY)...\(upperY) outside \(reference): \(context)")
                            compared += 1
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(compared, 1000)
    }

    func testVisibleChunksClippedToBounds() throws {
        // Streamed world: x 0...16383, y -32768...-1 (the surface is the top edge).
        let bounds = CellRange(x: 0...16383, y: -32768...(-1))
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 854, drawableHeight: 480,
                                                     center: CellPosition(x: 8192, y: 10_000),
                                                     worldBounds: bounds,
                                                     safeAreaInsets: Insets(top: 56)))
        XCTAssertEqual(viewport.visibleCellRange.y.upperBound, 27)
        let unclipped = viewport.visibleChunks
        let clipped = try XCTUnwrap(viewport.visibleChunks(clippedTo: bounds))
        XCTAssertEqual(unclipped.y.upperBound, 0)
        XCTAssertEqual(clipped.y.upperBound, -1)
        XCTAssertEqual(clipped.y.lowerBound, unclipped.y.lowerBound)
        XCTAssertEqual(clipped.x, unclipped.x)

        // Bounds covering the whole view clip nothing.
        let zeroInset = try XCTUnwrap(FixtureViewport(drawableWidth: 854, drawableHeight: 480,
                                                      center: CellPosition(x: 8192, y: 10_000),
                                                      worldBounds: bounds))
        XCTAssertEqual(zeroInset.visibleChunks(clippedTo: bounds), zeroInset.visibleChunks)
    }

    func testVisibleChunksClippedToDisjointBoundsIsNil() throws {
        // 10×5 cells around (0, 0): x -5...4, y -3...1.
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 100, drawableHeight: 53, longEdgeCells: 10))
        XCTAssertEqual(viewport.visibleCellRange, CellRange(x: -5...4, y: -3...1))
        XCTAssertNil(viewport.visibleChunks(clippedTo: CellRange(x: -5...4, y: 2...10)), "entirely above")
        XCTAssertNil(viewport.visibleChunks(clippedTo: CellRange(x: -100...(-6), y: -3...1)), "entirely left")
        XCTAssertNotNil(viewport.visibleChunks(clippedTo: CellRange(x: -5...4, y: 1...10)), "one shared row")
    }
}

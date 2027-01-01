import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The shapes, tones and outline every figure is built from. The witch's own
/// pictures are pinned in `WitchRasterizerPinTests`.
final class FigureCanvasTests: XCTestCase {
    private typealias Point = FigureCanvas.Point

    private struct Pixel: Hashable {
        let column: Int
        let row: Int

        init(_ column: Int, _ row: Int) {
            self.column = column
            self.row = row
        }
    }

    private static let tones = FigureCanvas.Tones(dark: 2, mid: 3, light: 4)
    private static let upright = FigureCanvas.Frame(up: Point(x: 0, y: -Point.one), facing: .right)
    /// One colour per ink index 0...4, told apart by red.
    private static let palette: [SIMD4<UInt8>] = [SIMD4(0, 0, 0, FigureCanvas.emptyAlpha)]
        + (1...4).map { SIMD4(UInt8($0), 10, 20, FigureCanvas.litAlpha) }

    /// A creature's picture and the witch's.
    private static let sides = [FigureCanvas.width, WitchRasterizer.width]

    private func center(_ column: Int, _ row: Int) -> Point {
        Point.pixelCenter(column: column, row: row)
    }

    /// The ink index of every pixel that is not empty.
    private func inks(of canvas: FigureCanvas) -> [Pixel: UInt8] {
        var pixels = [UInt8](repeating: 0xAB, count: 4 * canvas.side * canvas.side)
        canvas.writePixels(palette: Self.palette, into: &pixels)
        var inks: [Pixel: UInt8] = [:]
        for index in 0..<canvas.side * canvas.side where pixels[4 * index + 3] != 0 {
            inks[Pixel(index % canvas.side, index / canvas.side)] = pixels[4 * index]
        }
        return inks
    }

    // MARK: - Coordinates

    func testAWorldPositionMapsToCanvasUnitsWithYDown() {
        for origin in [CellPosition(x: 0, y: 0), CellPosition(x: -40, y: 7)] {
            let corner = FixedPoint(x: Int32(origin.x * 256), y: Int32(origin.y * 256))
            for side in Self.sides {
                let canvas = FigureCanvas(side: side)
                let bottomLeft = canvas.point(corner, origin: origin)
                XCTAssertEqual([bottomLeft.x, bottomLeft.y], [0, 64 * side], "\(origin)")
                let inside = canvas.point(corner + FixedPoint(x: 300, y: 100), origin: origin)
                XCTAssertEqual([inside.x, inside.y], [300, 64 * side - 100], "\(origin)")
            }
        }
    }

    func testAFarPositionIsClampedAndDrawsNothing() {
        var canvas = FigureCanvas()
        let far = canvas.point(FixedPoint(x: .max, y: .min), origin: CellPosition(x: 0, y: 0))
        XCTAssertEqual([far.x, far.y], [32768, 4096 + 32768])
        canvas.addCapsule(far, far, 200, 200)
        canvas.paint(Self.tones)
        canvas.stamp(far, 2)
        canvas.drawOutline()
        XCTAssertEqual(inks(of: canvas), [:])
    }

    // MARK: - Shapes

    func testACircleTakesTheThreeTonesFromTheUpperLeft() {
        var canvas = FigureCanvas()
        canvas.addCapsule(center(20, 30), center(20, 30), 64, 64)
        canvas.paint(Self.tones)
        XCTAssertEqual(inks(of: canvas), [
            Pixel(20, 29): 4, Pixel(19, 30): 4, Pixel(20, 30): 2, Pixel(21, 30): 2, Pixel(20, 31): 2
        ])
    }

    func testTheInsideOfAShapeIsTheMiddleTone() {
        var canvas = FigureCanvas()
        canvas.addCapsule(center(20, 30), center(40, 30), 320, 320)
        canvas.paint(Self.tones)
        XCTAssertEqual(inks(of: canvas)[Pixel(30, 30)], 3)
    }

    func testACapsuleTapersToItsEndRadius() {
        var canvas = FigureCanvas()
        canvas.addCapsule(center(10, 32), center(50, 32), 320, 64)
        canvas.paint(Self.tones)
        let columns = Dictionary(grouping: inks(of: canvas).keys, by: \.column).mapValues(\.count)
        XCTAssertEqual(columns[10], 11)
        XCTAssertEqual(columns[50], 3)
        for column in 11...50 {
            XCTAssertLessThanOrEqual(columns[column, default: 0], columns[column - 1, default: 0], "\(column)")
        }
    }

    func testACrossedPolygonHasNoHole() {
        var canvas = FigureCanvas()
        // A square walked twice: the even-odd rule would leave it empty.
        let corners = [Point(x: 640, y: 640), Point(x: 1280, y: 640), Point(x: 1280, y: 1280), Point(x: 640, y: 1280)]
        for index in 0..<8 { canvas.polygon[index] = corners[index % 4] }
        canvas.addPolygon(cornerCount: 8)
        canvas.paint(Self.tones)
        let square = Set((10..<20).flatMap { row in (10..<20).map { Pixel($0, row) } })
        XCTAssertEqual(Set(inks(of: canvas).keys), square)
    }

    func testAClippedShapeKeepsOnlyTheHeightsInRange() {
        var canvas = FigureCanvas()
        canvas.addCapsule(center(30, 30), center(30, 30), 320, 320)
        canvas.clipShape(from: center(30, 30), Self.upright, up: 64...128)
        canvas.paint(Self.tones)
        XCTAssertEqual(Set(inks(of: canvas).keys.map(\.row)), [28, 29])
    }

    func testPaintingClearsTheShapeForTheNextOne() {
        var canvas = FigureCanvas()
        canvas.addCapsule(center(10, 10), center(10, 10), 64, 64)
        canvas.paint(Self.tones)
        canvas.addCapsule(center(40, 40), center(40, 40), 64, 64)
        canvas.paint(FigureCanvas.Tones(dark: 1, mid: 1, light: 1))
        let inks = inks(of: canvas)
        XCTAssertEqual(inks[Pixel(10, 10)], 2)
        XCTAssertEqual(inks[Pixel(40, 40)], 1)
        XCTAssertEqual(inks.count, 10)
    }

    // MARK: - Outline, stamps and reuse

    func testTheOutlineSurroundsShapesAndStampsWithoutCoveringThem() {
        var canvas = FigureCanvas()
        canvas.stamp(center(20, 30), 3)
        canvas.stamp(center(0, 0), 4)
        canvas.drawOutline()
        XCTAssertEqual(inks(of: canvas), [
            Pixel(20, 30): 3, Pixel(20, 29): 1, Pixel(20, 31): 1, Pixel(19, 30): 1, Pixel(21, 30): 1,
            Pixel(0, 0): 4, Pixel(1, 0): 1, Pixel(0, 1): 1
        ])
    }

    func testAPointOnARowBoundaryBelongsToTheRowAbove() {
        var canvas = FigureCanvas()
        canvas.stamp(Point(x: 640, y: 640), 2)
        XCTAssertEqual(inks(of: canvas), [Pixel(10, 9): 2])
    }

    func testAStampOutsideTheCanvasDoesNothing() {
        for side in Self.sides {
            var canvas = FigureCanvas(side: side)
            for point in [center(-1, 5), center(side, 5), center(5, -1), center(5, side)] { canvas.stamp(point, 2) }
            canvas.drawOutline()
            XCTAssertEqual(inks(of: canvas), [:])
        }
    }

    func testTheLastColumnAndRowArePaintedAndOutlined() {
        for side in Self.sides {
            var canvas = FigureCanvas(side: side)
            let last = side - 1
            canvas.addCapsule(center(last, last), center(last, last), 64, 64)
            canvas.paint(Self.tones)
            canvas.drawOutline()
            XCTAssertEqual(inks(of: canvas), [
                Pixel(last, last): 2, Pixel(last - 1, last): 2, Pixel(last, last - 1): 2,
                Pixel(last - 1, last - 1): 1, Pixel(last - 2, last): 1, Pixel(last, last - 2): 1
            ], "side \(side)")
        }
    }

    func testAClearedCanvasDrawsLikeANewOne() {
        var used = FigureCanvas()
        used.addCapsule(center(5, 5), center(60, 60), 200, 300)
        used.paint(Self.tones)
        // Left unpainted, so `clear` has to drop the shape as well.
        used.addCapsule(center(60, 5), center(5, 60), 200, 300)
        used.clear()
        XCTAssertEqual(inks(of: used), [:])

        var new = FigureCanvas()
        func drawCapsule(on canvas: inout FigureCanvas) {
            canvas.addCapsule(center(20, 30), center(30, 20), 128, 64)
            canvas.paint(Self.tones)
            canvas.drawOutline()
        }
        drawCapsule(on: &used)
        drawCapsule(on: &new)
        XCTAssertFalse(inks(of: new).isEmpty)
        XCTAssertEqual(inks(of: used), inks(of: new))
    }

    func testAFrameMirrorsWithTheFacing() {
        let up = Point(x: 0, y: -Point.one)
        let right = FigureCanvas.Frame(up: up, facing: .right).at(center(10, 10), 64, 128)
        let left = FigureCanvas.Frame(up: up, facing: .left).at(center(10, 10), 64, 128)
        XCTAssertEqual([right.x, right.y], [center(11, 8).x, center(11, 8).y])
        XCTAssertEqual([left.x, left.y], [center(9, 8).x, center(9, 8).y])
    }
}

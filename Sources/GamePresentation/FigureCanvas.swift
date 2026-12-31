import SimulationCore

/// A square picture that shapes are painted into, 4 sub-pixels per cell: the
/// part of drawing a figure that does not depend on whose figure it is.
///
/// A shape is built with `addCapsule`, `addPolygon` and `clipShape`, then
/// `paint` colours it over everything before it and clears it for the next one.
/// Pixels hold ink indices; `writePixels` turns them into colours.
///
/// The arithmetic is integer, so every build and machine gives the same bytes.
/// Nothing here allocates while the canvas is uniquely held.
struct FigureCanvas: Sendable {
    /// Sub-pixels per side of a creature's picture: 16 cells. The witch's is
    /// larger (`WitchRasterizer.width`).
    static let width = 64
    static let height = width
    /// The size of a creature's picture as RGBA.
    static let byteCount = width * height * 4
    static let pixelsPerCell = 4
    static let unitsPerPixel = 64
    /// Above every height inside the picture, for `clipShape`.
    static let unlimited = 1 << 20

    /// Alpha is a class mark, not opacity: a glow or lit pixel is drawn fully
    /// opaque with its RGB as stored. Never blend with this alpha.
    static let emptyAlpha: UInt8 = 0
    static let glowAlpha: UInt8 = 128
    static let litAlpha: UInt8 = 255

    /// The two inks with the same index in every palette.
    static let emptyInk: UInt8 = 0
    static let outlineInk: UInt8 = 1

    /// A point or offset in canvas units, or a direction in Q12. x right, y down.
    struct Point: Sendable {
        /// The length of a direction.
        static let one = 4096

        var x: Int
        var y: Int

        static func + (left: Point, right: Point) -> Point {
            Point(x: left.x + right.x, y: left.y + right.y)
        }

        static func - (left: Point, right: Point) -> Point {
            Point(x: left.x - right.x, y: left.y - right.y)
        }

        static func midpoint(_ first: Point, _ second: Point) -> Point {
            Point(x: (first.x + second.x) >> 1, y: (first.y + second.y) >> 1)
        }

        static func pixelCenter(column: Int, row: Int) -> Point {
            Point(x: unitsPerPixel * column + unitsPerPixel / 2, y: unitsPerPixel * row + unitsPerPixel / 2)
        }

        /// The direction of `offset`, or nil without one.
        static func unit(_ offset: Point) -> Point? {
            let length = Int(IntegerMath.isqrt(UInt64(offset.dot(offset)) << 16))
            guard length > 0 else { return nil }
            return Point(x: roundedDivide(offset.x << 20, by: length), y: roundedDivide(offset.y << 20, by: length))
        }

        /// Rounded to nearest, halves away from zero. `divisor` must be positive.
        static func roundedDivide(_ dividend: Int, by divisor: Int) -> Int {
            let half = divisor / 2
            return dividend >= 0 ? (dividend + half) / divisor : -((half - dividend) / divisor)
        }

        func dot(_ other: Point) -> Int {
            x * other.x + y * other.y
        }

        func cross(_ other: Point) -> Int {
            x * other.y - y * other.x
        }

        func moved(along direction: Point, by distance: Int) -> Point {
            self + Point(x: Point.roundedDivide(distance * direction.x, by: Point.one),
                         y: Point.roundedDivide(distance * direction.y, by: Point.one))
        }
    }

    /// The axes of one body part, so that its details turn and mirror with it.
    struct Frame: Sendable {
        let forward: Point
        let up: Point

        init(forward: Point, up: Point) {
            self.forward = forward
            self.up = up
        }

        init(up: Point, facing: RagdollFacing) {
            self.init(forward: facing == .right ? Point(x: -up.y, y: up.x) : Point(x: up.y, y: -up.x), up: up)
        }

        func at(_ origin: Point, _ forwardOffset: Int, _ upOffset: Int) -> Point {
            let offset = Point(x: forwardOffset * forward.x + upOffset * up.x,
                               y: forwardOffset * forward.y + upOffset * up.y)
            return origin + Point(x: Point.roundedDivide(offset.x, by: Point.one),
                                  y: Point.roundedDivide(offset.y, by: Point.one))
        }
    }

    /// The ink indices of a shape's three tones; 0 is empty.
    struct Tones: Sendable {
        let dark, mid, light: UInt8
    }

    /// One bit per column. The bits from `side` up stay clear.
    private typealias PixelRow = UInt128

    /// Sub-pixels per side.
    let side: Int
    /// The corners `addPolygon` reads, in canvas units.
    var polygon: [Point]
    /// One ink index per pixel.
    private var inks: [UInt8]
    /// The shape being built and everything painted so far: one word per row,
    /// bit = column.
    private var shape: [PixelRow]
    private var occupied: [PixelRow]

    init(side: Int = FigureCanvas.width) {
        precondition(side > 0 && side <= PixelRow.bitWidth && side.isMultiple(of: Self.pixelsPerCell))
        self.side = side
        polygon = Array(repeating: Point(x: 0, y: 0), count: 8)
        inks = Array(repeating: Self.emptyInk, count: side * side)
        shape = Array(repeating: 0, count: side)
        occupied = Array(repeating: 0, count: side)
    }

    // MARK: - Setup and output

    mutating func clear() {
        var index = 0
        while index < inks.count {
            inks[index] = Self.emptyInk
            index += 1
        }
        var row = 0
        while row < side {
            shape[row] = 0
            occupied[row] = 0
            row += 1
        }
    }

    /// A world position in canvas units (64 per sub-pixel, y down), where `origin`
    /// is the lower left cell of the picture.
    func point(_ position: FixedPoint, origin: CellPosition) -> Point {
        Point(x: Self.clamp(Int(position.x) - origin.x * 256),
              y: side * Self.unitsPerPixel - Self.clamp(Int(position.y) - origin.y * 256))
    }

    /// 128 cells to each side, which keeps every product within 64 bits.
    private static func clamp(_ value: Int) -> Int {
        min(max(value, -32768), 32768)
    }

    /// Overwrites `pixels` (RGBA, row 0 on top, 4 bytes per pixel). `palette` holds
    /// one colour per ink index.
    func writePixels(palette: [SIMD4<UInt8>], into pixels: inout [UInt8]) {
        var index = 0
        while index < inks.count {
            let color = palette[Int(inks[index])]
            pixels[4 * index] = color.x
            pixels[4 * index + 1] = color.y
            pixels[4 * index + 2] = color.z
            pixels[4 * index + 3] = color.w
            index += 1
        }
    }

    // MARK: - Shapes

    /// The pixel that holds a point. World cells are half-open upward and canvas
    /// rows run down, so a point on a row boundary belongs to the row above it:
    /// the pixel always lies in the point's floored world cell.
    private static func pixel(of point: Point) -> (column: Int, row: Int) {
        (point.x >> 6, (point.y - 1) >> 6)
    }

    /// The first and last pixel index whose centre lies in `lower...upper`,
    /// clipped to the canvas. First is above last when there is none.
    private func pixelSpan(_ lower: Int, _ upper: Int) -> (first: Int, last: Int) {
        (max((lower + 31) >> 6, 0), min((upper - 32) >> 6, side - 1))
    }

    /// Adds a capsule whose radius runs from `startRadius` to `endRadius`. Equal
    /// ends give a circle.
    mutating func addCapsule(_ start: Point, _ end: Point, _ startRadius: Int, _ endRadius: Int) {
        let along = end - start
        let squaredLength = along.dot(along)
        let columns = pixelSpan(min(start.x - startRadius, end.x - endRadius),
                                max(start.x + startRadius, end.x + endRadius))
        let rows = pixelSpan(min(start.y - startRadius, end.y - endRadius),
                             max(start.y + startRadius, end.y + endRadius))
        var row = rows.first
        while row <= rows.last {
            var bits: PixelRow = 0
            var column = columns.first
            while column <= columns.last {
                let offset = Point.pixelCenter(column: column, row: row) - start
                let fraction = squaredLength == 0
                    ? 0 : min(max((offset.dot(along) << 16) / squaredLength, 0), 65536)
                let distance = offset - Point(x: (along.x * fraction) >> 16, y: (along.y * fraction) >> 16)
                let radius = startRadius + (((endRadius - startRadius) * fraction) >> 16)
                if distance.dot(distance) <= radius * radius { bits |= 1 << PixelRow(column) }
                column += 1
            }
            shape[row] |= bits
            row += 1
        }
    }

    /// Adds the first `cornerCount` corners of `polygon` with non-zero winding,
    /// so that crossed hems leave no hole.
    mutating func addPolygon(cornerCount: Int) {
        var lower = polygon[0], upper = polygon[0]
        var index = 1
        while index < cornerCount {
            lower = Point(x: min(lower.x, polygon[index].x), y: min(lower.y, polygon[index].y))
            upper = Point(x: max(upper.x, polygon[index].x), y: max(upper.y, polygon[index].y))
            index += 1
        }
        let columns = pixelSpan(lower.x, upper.x)
        let rows = pixelSpan(lower.y, upper.y)
        var row = rows.first
        while row <= rows.last {
            var column = columns.first
            while column <= columns.last {
                if winding(around: Point.pixelCenter(column: column, row: row), cornerCount: cornerCount) != 0 {
                    shape[row] |= 1 << PixelRow(column)
                }
                column += 1
            }
            row += 1
        }
    }

    private func winding(around center: Point, cornerCount: Int) -> Int {
        var winding = 0
        var start = polygon[cornerCount - 1]
        var index = 0
        while index < cornerCount {
            let end = polygon[index]
            let startsAbove = start.y <= center.y, endsAbove = end.y <= center.y
            if startsAbove != endsAbove {
                let side = (end - start).cross(center - start)
                if startsAbove && side > 0 { winding += 1 }
                if endsAbove && side < 0 { winding -= 1 }
            }
            start = end
            index += 1
        }
        return winding
    }

    /// Keeps the part of the shape whose height along `frame` above `origin` is
    /// in `up`.
    mutating func clipShape(from origin: Point, _ frame: Frame, up: ClosedRange<Int>) {
        var row = 0
        while row < side {
            var rest = shape[row]
            while rest != 0 {
                let column = rest.trailingZeroBitCount
                rest &= rest - 1
                let height = (Point.pixelCenter(column: column, row: row) - origin).dot(frame.up)
                if height < up.lowerBound * Point.one || height > up.upperBound * Point.one {
                    shape[row] &= ~(1 << PixelRow(column))
                }
            }
            row += 1
        }
    }

    /// Paints the shape with light from the upper left of the screen, and clears
    /// it for the next one.
    mutating func paint(_ tones: Tones) {
        var row = 0
        var above: PixelRow = 0
        while row < side {
            let current = shape[row]
            let below = row + 1 < side ? shape[row + 1] : 0
            let lowerRight = below >> 1, upperLeft = above << 1
            let dark = current & ~lowerRight
            let light = current & ~upperLeft & lowerRight
            setInk(tones.dark, columns: dark, row: row)
            setInk(tones.light, columns: light, row: row)
            setInk(tones.mid, columns: current & ~dark & ~light, row: row)
            occupied[row] |= current
            shape[row] = 0
            above = current
            row += 1
        }
    }

    /// Paints the pixel that holds a point; outside the picture it does nothing.
    mutating func stamp(_ point: Point, _ ink: UInt8) {
        let pixel = Self.pixel(of: point)
        guard setInk(ink, column: pixel.column, row: pixel.row) else { return }
        occupied[pixel.row] |= 1 << UInt64(pixel.column)
    }

    /// Puts the outline ink on every empty neighbour of what was painted and
    /// stamped so far.
    mutating func drawOutline() {
        // The shift left would carry the last column out of the picture.
        let columns = ~(0 as PixelRow) >> PixelRow(PixelRow.bitWidth - side)
        var row = 0
        while row < side {
            let above = row > 0 ? occupied[row - 1] : 0
            let below = row + 1 < side ? occupied[row + 1] : 0
            let sides = occupied[row] << 1 | occupied[row] >> 1
            setInk(Self.outlineInk, columns: (above | below | sides) & ~occupied[row] & columns, row: row)
            row += 1
        }
    }

    /// Returns whether the pixel is in the canvas.
    @discardableResult
    private mutating func setInk(_ ink: UInt8, column: Int, row: Int) -> Bool {
        guard column >= 0, column < side, row >= 0, row < side else { return false }
        inks[row * side + column] = ink
        return true
    }

    private mutating func setInk(_ ink: UInt8, columns: PixelRow, row: Int) {
        var rest = columns
        while rest != 0 {
            inks[row * side + rest.trailingZeroBitCount] = ink
            rest &= rest - 1
        }
    }
}

import SimulationCore

/// Draws the witch's posed joints into a 64 by 64 picture, 4 sub-pixels per cell.
///
/// The picture depends only on the arguments of the call. The arithmetic is
/// integer, so every build and machine gives the same bytes.
///
/// A call allocates nothing while the rasteriser and the pixel array are each
/// uniquely held. Copying the `WitchRasterizer`, or keeping a copy of the pixel
/// array, makes the next call allocate through copy-on-write: keep one `var` of
/// each and pass the array `inout`.
public struct WitchRasterizer: Sendable {
    /// Sub-pixels per side: 16 cells, so that a lying body fits.
    public static let width = 64
    public static let height = 64
    public static let pixelsPerCell = 4
    public static let byteCount = width * height * 4

    /// Alpha is a class mark, not opacity: a glow or lit pixel is drawn fully
    /// opaque with its RGB as stored. Never blend with this alpha.
    public static let emptyAlpha: UInt8 = 0
    public static let glowAlpha: UInt8 = 128
    public static let litAlpha: UInt8 = 255

    /// Scratch, overwritten by every call. Points are in buffer units.
    private var points: [Vector]
    private var polygon: [Vector]
    /// One `Ink` raw value per pixel.
    private var inks: [UInt8]
    /// The shape being built and everything painted so far: one word per row,
    /// bit = column.
    private var shape: [UInt64]
    private var occupied: [UInt64]
    /// RGBA per `Ink` raw value. Stored, so that no call initialises a static.
    private let palette: [SIMD4<UInt8>]

    public init() {
        points = Array(repeating: Vector(x: 0, y: 0), count: WitchRig.Joint.allCases.count)
        polygon = Array(repeating: Vector(x: 0, y: 0), count: 8)
        inks = Array(repeating: Ink.empty.rawValue, count: Self.width * Self.height)
        shape = Array(repeating: 0, count: Self.height)
        occupied = Array(repeating: 0, count: Self.height)
        palette = Ink.allCases.map(\.color)
    }

    /// Overwrites every byte of `pixels` (RGBA, row 0 on top) and returns the
    /// lower left cell of the 16 by 16 cells the picture covers.
    ///
    /// `joints` holds one world position per `WitchRig.Joint`, `pixels` has
    /// `byteCount` bytes. Parts outside the picture are clipped.
    public mutating func rasterize(joints: [FixedPoint], facing: RagdollFacing,
                                   isHatWorn: Bool, isWandHeld: Bool,
                                   into pixels: inout [UInt8]) -> CellPosition {
        precondition(joints.count == points.count && pixels.count == Self.byteCount)
        clearScratch()
        let origin = readPoints(joints)

        let root = point(.root), chest = point(.chest), head = point(.head)
        let torsoUp = Vector.unit(chest - root) ?? Vector(x: 0, y: -Vector.one)
        let torso = Frame(up: torsoUp, facing: facing)
        let face = Frame(up: Vector.unit(head - chest) ?? torsoUp, facing: facing)

        drawArm(elbow: .elbowFar, hand: .handFar, sleeve: .farArm, skin: .farSkin)
        drawLeg(knee: .kneeFar, foot: .footFar, cloth: .farArm, boot: .farBoot, torso: torso)
        drawLeg(knee: .kneeNear, foot: .footNear, cloth: .hat, boot: .leather, torso: torso)
        addCapsule(face.at(head, -115, 51), point(.hairTip), 166, 83)
        paint(.hair)
        drawTorso(torso)
        drawHead(face, torso: torso)
        if isHatWorn { drawHat(facing: facing, torso: torso) }
        if isWandHeld { drawWand(torso) }
        drawArm(elbow: .elbowNear, hand: .handNear, sleeve: .cloth, skin: .skin)
        drawOutline()
        if isWandHeld { drawGlow() }
        writePixels(into: &pixels)
        return origin
    }

    /// `rasterize` for the hat alone, off her head and upright. `joints` holds one
    /// world position per joint in `WitchRig.hatJoints` order; the picture is
    /// centered on the first, the hat's base.
    public mutating func rasterizeHat(joints: [FixedPoint], facing: RagdollFacing,
                                      into pixels: inout [UInt8]) -> CellPosition {
        precondition(joints.count == 4 && pixels.count == Self.byteCount)
        clearScratch()
        let origin = Self.originCell(around: joints[0])
        // By name, not from `hatJoints`: the first use of that static allocates.
        points[WitchRig.Joint.hatBase.rawValue] = Self.bufferPoint(joints[0], origin: origin)
        points[WitchRig.Joint.hatFront.rawValue] = Self.bufferPoint(joints[1], origin: origin)
        points[WitchRig.Joint.hatBack.rawValue] = Self.bufferPoint(joints[2], origin: origin)
        points[WitchRig.Joint.hatTip.rawValue] = Self.bufferPoint(joints[3], origin: origin)
        drawHat(facing: facing, torso: Frame(up: Vector(x: 0, y: -Vector.one), facing: facing))
        drawOutline()
        writePixels(into: &pixels)
        return origin
    }

    // MARK: - Setup and output

    private mutating func clearScratch() {
        var index = 0
        while index < inks.count {
            inks[index] = Ink.empty.rawValue
            index += 1
        }
        var row = 0
        while row < Self.height {
            shape[row] = 0
            occupied[row] = 0
            row += 1
        }
    }

    /// Moves the joints into buffer units (64 per sub-pixel, y down) and returns
    /// the origin cell. It hangs on the root alone, so it does not jump as limbs
    /// swing.
    private mutating func readPoints(_ joints: [FixedPoint]) -> CellPosition {
        let origin = Self.originCell(around: joints[WitchRig.Joint.root.rawValue])
        var index = 0
        while index < joints.count {
            points[index] = Self.bufferPoint(joints[index], origin: origin)
            index += 1
        }
        return origin
    }

    /// The lower left cell of a picture centered on the cell of `center`.
    private static func originCell(around center: FixedPoint) -> CellPosition {
        CellPosition(x: (Int(center.x) >> 8) - width / pixelsPerCell / 2,
                     y: (Int(center.y) >> 8) - height / pixelsPerCell / 2)
    }

    private static func bufferPoint(_ position: FixedPoint, origin: CellPosition) -> Vector {
        Vector(x: clamp(Int(position.x) - origin.x * 256),
               y: height * unitsPerPixel - clamp(Int(position.y) - origin.y * 256))
    }

    /// 128 cells to each side, which keeps every product within 64 bits.
    private static func clamp(_ value: Int) -> Int {
        min(max(value, -32768), 32768)
    }

    private func point(_ joint: WitchRig.Joint) -> Vector {
        points[joint.rawValue]
    }

    private func writePixels(into pixels: inout [UInt8]) {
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

    // MARK: - Body parts, in buffer units

    private mutating func drawArm(elbow: WitchRig.Joint, hand: WitchRig.Joint, sleeve: Ramp, skin: Ramp) {
        addCapsule(point(.chest), point(elbow), 96, 83)
        paint(sleeve)
        addCapsule(point(elbow), point(hand), 77, 64)
        paint(sleeve.mid)
        addCapsule(point(hand), point(hand), 77, 77)
        paint(skin)
    }

    /// The toes follow the torso, not the shin: a bent standing knee would push
    /// a shin-perpendicular toe below the ground.
    private mutating func drawLeg(knee: WitchRig.Joint, foot: WitchRig.Joint, cloth: Ramp, boot: Ramp,
                                  torso: Frame) {
        let ankle = point(foot)
        addCapsule(point(.root), point(knee), 109, 90)
        paint(cloth)
        addCapsule(point(knee), ankle, 83, 70)
        paint(cloth.mid)
        let shin = Vector.unit(point(knee) - ankle) ?? torso.up
        addCapsule(ankle.moved(along: shin, by: 179), ankle, 70, 70)
        paint(boot)
        addCapsule(torso.at(ankle, -51, -16), torso.at(ankle, 179, -16), 54, 54)
        paint(boot)
    }

    private mutating func drawTorso(_ torso: Frame) {
        let root = point(.root), chest = point(.chest)
        addCapsule(root, chest, 192, 186)
        paint(.cloth)
        addCapsule(torso.at(chest, -141, -19), torso.at(root, 141, 64), 38, 38)
        paint(.leather1)

        let hemDirection = Vector.unit(point(.hemFront) - point(.hemBack)) ?? torso.forward
        let back = point(.hemBack).moved(along: hemDirection, by: -48)
        let front = point(.hemFront).moved(along: hemDirection, by: 48)
        let middle = torso.at(Vector.midpoint(point(.hemBack), point(.hemFront)), 0, -38)
        let backNotch = torso.at(Vector.midpoint(back, middle), 0, 96)
        let frontNotch = torso.at(Vector.midpoint(middle, front), 0, 96)
        polygon[0] = torso.at(root, -192, 77)
        polygon[1] = back
        polygon[2] = backNotch
        polygon[3] = middle
        polygon[4] = frontNotch
        polygon[5] = front
        polygon[6] = torso.at(root, 192, 77)
        addPolygon(cornerCount: 7)
        paint(.cloth)
        addCapsule(torso.at(root, -64, -64), torso.at(backNotch, 0, 64), 32, 32)
        addCapsule(torso.at(root, 64, -64), torso.at(frontNotch, 0, 64), 32, 32)
        paint(.cloth1)

        addCapsule(torso.at(root, -192, 83), torso.at(root, 192, 83), 64, 64)
        paint(.leather1)
        stamp(torso.at(root, 32, 83), .buckle)
        addCapsule(torso.at(root, -166, 38), torso.at(root, -192, -150), 83, 83)
        paint(.green)
        stamp(torso.at(root, -166, 102), .leather2)
    }

    private mutating func drawHead(_ face: Frame, torso: Frame) {
        let head = point(.head)
        addCapsule(torso.at(point(.chest), 0, 90), head, 58, 58)
        paint(.skin1)
        addCapsule(head, head, 218, 218)
        paint(.skin1)
        addCapsule(face.at(head, -32, 166), face.at(head, -192, 13), 96, 96)
        paint(.hair1)
        let crown = face.at(head, -19, 32)
        addCapsule(crown, crown, 224, 224)
        clipShape(from: head, face, up: 58...Self.unlimited)
        paint(.hair)
        stamp(face.at(head, 122, 19), .outline)
        stamp(face.at(head, 122, -45), .outline)
        stamp(face.at(head, 128, -90), .skin2)
        stamp(face.at(head, 77, -128), .skin0)
    }

    private mutating func drawHat(facing: RagdollFacing, torso: Frame) {
        let base = point(.hatBase), tip = point(.hatTip)
        // The joints are already mirrored, so this forward is never negated.
        let forward = Vector.unit(point(.hatFront) - point(.hatBack)) ?? torso.forward
        var up = facing == .right ? Vector(x: forward.y, y: -forward.x) : Vector(x: -forward.y, y: forward.x)
        if (tip - base).dot(up) < 0 { up = Vector(x: -up.x, y: -up.y) }
        let hat = Frame(forward: forward, up: up)

        let middle = Vector.midpoint(base, tip)
        polygon[0] = hat.at(base, -211, 38)
        polygon[1] = hat.at(middle, -134, 0)
        polygon[2] = tip
        polygon[3] = hat.at(middle, 96, 0)
        polygon[4] = hat.at(base, 211, 38)
        addPolygon(cornerCount: 5)
        paint(.hat)
        addPolygon(cornerCount: 5)
        clipShape(from: base, hat, up: 90...166)
        paint(.leather1)
        stamp(hat.at(base, 38, 128), .buckle)
        addCapsule(point(.hatBack), base, 64, 90)
        addCapsule(base, point(.hatFront), 90, 64)
        paint(.hat)
    }

    private mutating func drawWand(_ torso: Frame) {
        let hand = point(.handNear), tip = point(.wandTip)
        let direction = Vector.unit(tip - hand) ?? torso.up
        let butt = hand.moved(along: direction, by: -160)
        addCapsule(butt, tip, 48, 48)
        paint(.wood)
        addCapsule(butt, hand, 58, 58)
        paint(.leather1)
    }

    /// Every empty neighbour of the figure. Under a sole this is the lowest row
    /// of the character box.
    private mutating func drawOutline() {
        var row = 0
        while row < Self.height {
            let above = row > 0 ? occupied[row - 1] : 0
            let below = row + 1 < Self.height ? occupied[row + 1] : 0
            let sides = occupied[row] << 1 | occupied[row] >> 1
            setInk(.outline, columns: (above | below | sides) & ~occupied[row], row: row)
            row += 1
        }
    }

    /// 3 by 3 pixels over everything else, without an outline.
    private mutating func drawGlow() {
        let center = Self.pixel(of: point(.wandTip))
        var rowOffset = -1
        while rowOffset <= 1 {
            var columnOffset = -1
            while columnOffset <= 1 {
                let ink: Ink = switch abs(rowOffset) + abs(columnOffset) {
                case 0: .glow2
                case 1: .glow1
                default: .glow0
                }
                setInk(ink, column: center.column + columnOffset, row: center.row + rowOffset)
                columnOffset += 1
            }
            rowOffset += 1
        }
    }

    // MARK: - Shapes

    private static let unitsPerPixel = 64
    private static let unlimited = 1 << 20

    /// The pixel that holds a point. World cells are half-open upward and buffer
    /// rows run down, so a point on a row boundary belongs to the row above it:
    /// the pixel always lies in the point's floored world cell.
    private static func pixel(of point: Vector) -> (column: Int, row: Int) {
        (point.x >> 6, (point.y - 1) >> 6)
    }

    /// The first and last pixel index whose centre lies in `lower...upper`,
    /// clipped to the buffer. First is above last when there is none.
    private static func pixelSpan(_ lower: Int, _ upper: Int) -> (first: Int, last: Int) {
        (max((lower + 31) >> 6, 0), min((upper - 32) >> 6, width - 1))
    }

    /// Adds a capsule whose radius runs from `startRadius` to `endRadius`. Equal
    /// ends give a circle.
    private mutating func addCapsule(_ start: Vector, _ end: Vector, _ startRadius: Int, _ endRadius: Int) {
        let along = end - start
        let squaredLength = along.dot(along)
        let columns = Self.pixelSpan(min(start.x - startRadius, end.x - endRadius),
                                     max(start.x + startRadius, end.x + endRadius))
        let rows = Self.pixelSpan(min(start.y - startRadius, end.y - endRadius),
                                  max(start.y + startRadius, end.y + endRadius))
        var row = rows.first
        while row <= rows.last {
            var bits: UInt64 = 0
            var column = columns.first
            while column <= columns.last {
                let offset = Vector.pixelCenter(column: column, row: row) - start
                let fraction = squaredLength == 0
                    ? 0 : min(max((offset.dot(along) << 16) / squaredLength, 0), 65536)
                let distance = offset - Vector(x: (along.x * fraction) >> 16, y: (along.y * fraction) >> 16)
                let radius = startRadius + (((endRadius - startRadius) * fraction) >> 16)
                if distance.dot(distance) <= radius * radius { bits |= 1 << UInt64(column) }
                column += 1
            }
            shape[row] |= bits
            row += 1
        }
    }

    /// Adds the first `cornerCount` corners of `polygon` with non-zero winding,
    /// so that crossed hems leave no hole.
    private mutating func addPolygon(cornerCount: Int) {
        var lower = polygon[0], upper = polygon[0]
        var index = 1
        while index < cornerCount {
            lower = Vector(x: min(lower.x, polygon[index].x), y: min(lower.y, polygon[index].y))
            upper = Vector(x: max(upper.x, polygon[index].x), y: max(upper.y, polygon[index].y))
            index += 1
        }
        let columns = Self.pixelSpan(lower.x, upper.x)
        let rows = Self.pixelSpan(lower.y, upper.y)
        var row = rows.first
        while row <= rows.last {
            var column = columns.first
            while column <= columns.last {
                if winding(around: Vector.pixelCenter(column: column, row: row), cornerCount: cornerCount) != 0 {
                    shape[row] |= 1 << UInt64(column)
                }
                column += 1
            }
            row += 1
        }
    }

    private func winding(around center: Vector, cornerCount: Int) -> Int {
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
    private mutating func clipShape(from origin: Vector, _ frame: Frame, up: ClosedRange<Int>) {
        var row = 0
        while row < Self.height {
            var rest = shape[row]
            while rest != 0 {
                let column = rest.trailingZeroBitCount
                rest &= rest - 1
                let height = (Vector.pixelCenter(column: column, row: row) - origin).dot(frame.up)
                if height < up.lowerBound * Vector.one || height > up.upperBound * Vector.one {
                    shape[row] &= ~(1 << UInt64(column))
                }
            }
            row += 1
        }
    }

    /// Paints the shape with light from the upper left of the screen, and clears
    /// it for the next one.
    private mutating func paint(_ ramp: Ramp) {
        var row = 0
        var above: UInt64 = 0
        while row < Self.height {
            let current = shape[row]
            let below = row + 1 < Self.height ? shape[row + 1] : 0
            let lowerRight = below >> 1, upperLeft = above << 1
            let dark = current & ~lowerRight
            let light = current & ~upperLeft & lowerRight
            setInk(ramp.dark, columns: dark, row: row)
            setInk(ramp.light, columns: light, row: row)
            setInk(ramp.mid, columns: current & ~dark & ~light, row: row)
            occupied[row] |= current
            shape[row] = 0
            above = current
            row += 1
        }
    }

    private mutating func paint(_ ink: Ink) {
        paint(Ramp(dark: ink, mid: ink, light: ink))
    }

    private mutating func stamp(_ point: Vector, _ ink: Ink) {
        let pixel = Self.pixel(of: point)
        guard setInk(ink, column: pixel.column, row: pixel.row) else { return }
        occupied[pixel.row] |= 1 << UInt64(pixel.column)
    }

    /// Returns whether the pixel is in the buffer.
    @discardableResult
    private mutating func setInk(_ ink: Ink, column: Int, row: Int) -> Bool {
        guard column >= 0, column < Self.width, row >= 0, row < Self.height else { return false }
        inks[row * Self.width + column] = ink.rawValue
        return true
    }

    private mutating func setInk(_ ink: Ink, columns: UInt64, row: Int) {
        var rest = columns
        while rest != 0 {
            inks[row * Self.width + rest.trailingZeroBitCount] = ink.rawValue
            rest &= rest - 1
        }
    }
}

// MARK: - Geometry

/// A point or offset in buffer units, or a direction in Q12. x right, y down.
private struct Vector: Sendable {
    /// The length of a direction.
    static let one = 4096

    var x: Int
    var y: Int

    static func + (left: Vector, right: Vector) -> Vector {
        Vector(x: left.x + right.x, y: left.y + right.y)
    }

    static func - (left: Vector, right: Vector) -> Vector {
        Vector(x: left.x - right.x, y: left.y - right.y)
    }

    static func midpoint(_ first: Vector, _ second: Vector) -> Vector {
        Vector(x: (first.x + second.x) >> 1, y: (first.y + second.y) >> 1)
    }

    static func pixelCenter(column: Int, row: Int) -> Vector {
        Vector(x: 64 * column + 32, y: 64 * row + 32)
    }

    /// The direction of `offset`, or nil without one.
    static func unit(_ offset: Vector) -> Vector? {
        let length = Int(IntegerMath.isqrt(UInt64(offset.dot(offset)) << 16))
        guard length > 0 else { return nil }
        return Vector(x: roundedDivide(offset.x << 20, by: length), y: roundedDivide(offset.y << 20, by: length))
    }

    /// Rounded to nearest, halves away from zero. `divisor` must be positive.
    static func roundedDivide(_ dividend: Int, by divisor: Int) -> Int {
        let half = divisor / 2
        return dividend >= 0 ? (dividend + half) / divisor : -((half - dividend) / divisor)
    }

    func dot(_ other: Vector) -> Int {
        x * other.x + y * other.y
    }

    func cross(_ other: Vector) -> Int {
        x * other.y - y * other.x
    }

    func moved(along direction: Vector, by distance: Int) -> Vector {
        self + Vector(x: Vector.roundedDivide(distance * direction.x, by: Vector.one),
                      y: Vector.roundedDivide(distance * direction.y, by: Vector.one))
    }
}

/// The axes of one body part, so that its details turn and mirror with it.
private struct Frame {
    let forward: Vector
    let up: Vector

    init(forward: Vector, up: Vector) {
        self.forward = forward
        self.up = up
    }

    init(up: Vector, facing: RagdollFacing) {
        self.init(forward: facing == .right ? Vector(x: -up.y, y: up.x) : Vector(x: up.y, y: -up.x), up: up)
    }

    func at(_ origin: Vector, _ forwardOffset: Int, _ upOffset: Int) -> Vector {
        let offset = Vector(x: forwardOffset * forward.x + upOffset * up.x,
                            y: forwardOffset * forward.y + upOffset * up.y)
        return origin + Vector(x: Vector.roundedDivide(offset.x, by: Vector.one),
                               y: Vector.roundedDivide(offset.y, by: Vector.one))
    }
}

// MARK: - Colours

/// The palette. A higher number is a lighter tone.
private enum Ink: UInt8, CaseIterable {
    case empty, outline
    case cloth0, cloth1, cloth2, cloth3, cloth4
    case skin0, skin1, skin2
    case hair0, hair1, hair2
    case leather0, leather1, leather2
    case wood0, wood1, wood2
    case glow0, glow1, glow2
    case green0, green1
    case buckle

    var color: SIMD4<UInt8> {
        switch self {
        case .empty: SIMD4(0, 0, 0, WitchRasterizer.emptyAlpha)
        case .outline: lit(12, 9, 17)
        case .cloth0: lit(20, 14, 30)
        case .cloth1: lit(36, 27, 52)
        case .cloth2: lit(56, 42, 80)
        case .cloth3: lit(84, 64, 114)
        case .cloth4: lit(118, 92, 150)
        case .skin0: lit(138, 98, 92)
        case .skin1: lit(196, 150, 130)
        case .skin2: lit(228, 186, 160)
        case .hair0: lit(24, 18, 26)
        case .hair1: lit(44, 32, 44)
        case .hair2: lit(74, 54, 62)
        case .leather0: lit(34, 27, 30)
        case .leather1: lit(66, 52, 48)
        case .leather2: lit(102, 82, 70)
        case .wood0: lit(92, 60, 38)
        case .wood1: lit(138, 98, 62)
        case .wood2: lit(176, 134, 88)
        case .glow0: glow(80, 170, 210)
        case .glow1: glow(160, 232, 255)
        case .glow2: glow(240, 252, 255)
        case .green0: lit(50, 120, 66)
        case .green1: lit(104, 196, 98)
        case .buckle: lit(196, 160, 70)
        }
    }

    private func lit(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> SIMD4<UInt8> {
        SIMD4(red, green, blue, WitchRasterizer.litAlpha)
    }

    private func glow(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> SIMD4<UInt8> {
        SIMD4(red, green, blue, WitchRasterizer.glowAlpha)
    }
}

/// The three tones of a shape. Computed, so that no call initialises a static.
private struct Ramp {
    let dark: Ink
    let mid: Ink
    let light: Ink

    static var cloth: Ramp { Ramp(dark: .cloth1, mid: .cloth2, light: .cloth3) }
    static var hat: Ramp { Ramp(dark: .cloth0, mid: .cloth1, light: .cloth2) }
    static var farArm: Ramp { Ramp(dark: .cloth0, mid: .cloth1, light: .cloth1) }
    static var skin: Ramp { Ramp(dark: .skin0, mid: .skin1, light: .skin2) }
    static var farSkin: Ramp { Ramp(dark: .skin0, mid: .skin0, light: .skin1) }
    static var hair: Ramp { Ramp(dark: .hair0, mid: .hair1, light: .hair2) }
    static var leather: Ramp { Ramp(dark: .leather0, mid: .leather1, light: .leather2) }
    static var farBoot: Ramp { Ramp(dark: .leather0, mid: .leather0, light: .leather1) }
    static var wood: Ramp { Ramp(dark: .wood0, mid: .wood1, light: .wood2) }
    static var green: Ramp { Ramp(dark: .green0, mid: .green0, light: .green1) }
}

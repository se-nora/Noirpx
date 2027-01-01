import SimulationCore

/// Draws the witch's posed joints into a 96 by 96 picture, 4 sub-pixels per cell.
///
/// Lengths in the drawing code are written for the figure of
/// `WitchRig.referenceHeight`, as the rig's tables are; the shape and geometry
/// functions of this file scale them to her box. Line weights and small details
/// are counted in whole pixels instead and do not scale.
///
/// The picture depends only on the arguments of the call. The arithmetic is
/// integer, so every build and machine gives the same bytes.
///
/// A call allocates nothing while the rasteriser and the pixel array are each
/// uniquely held. Copying the `WitchRasterizer`, or keeping a copy of the pixel
/// array, makes the next call allocate through copy-on-write: keep one `var` of
/// each and pass the array `inout`.
public struct WitchRasterizer: Sendable {
    /// Sub-pixels per side: 24 cells, so that a body stretched out from the root
    /// fits in every direction.
    public static let width = 96
    public static let height = width
    public static let pixelsPerCell = FigureCanvas.pixelsPerCell
    public static let byteCount = width * height * 4

    /// Alpha is a class mark, not opacity: a glow or lit pixel is drawn fully
    /// opaque with its RGB as stored. Never blend with this alpha.
    public static let emptyAlpha = FigureCanvas.emptyAlpha
    public static let glowAlpha = FigureCanvas.glowAlpha
    public static let litAlpha = FigureCanvas.litAlpha

    private typealias Point = FigureCanvas.Point

    /// Scratch, overwritten by every call. Points are in canvas units.
    private var points: [Point]
    private var canvas = FigureCanvas(side: Self.width)
    /// RGBA per `Ink` raw value. Stored, so that no call initialises a static.
    private let palette: [SIMD4<UInt8>]

    public init() {
        points = Array(repeating: Point(x: 0, y: 0), count: WitchRig.Joint.allCases.count)
        palette = Ink.allCases.map(\.color)
    }

    /// Overwrites every byte of `pixels` (RGBA, row 0 on top) and returns the
    /// lower left cell of the 24 by 24 cells the picture covers.
    ///
    /// `joints` holds one world position per `WitchRig.Joint`, `pixels` has
    /// `byteCount` bytes. Parts outside the picture are clipped.
    public mutating func rasterize(joints: [FixedPoint], facing: RagdollFacing,
                                   isHatWorn: Bool, isWandHeld: Bool,
                                   into pixels: inout [UInt8]) -> CellPosition {
        precondition(joints.count == points.count && pixels.count == Self.byteCount)
        canvas.clear()
        let origin = readPoints(joints)

        let root = point(.root), chest = point(.chest), head = point(.head)
        let torsoUp = Point.unit(chest - root) ?? Point(x: 0, y: -Point.one)
        let torso = Frame(up: torsoUp, facing: facing)
        let face = Frame(up: Point.unit(head - chest) ?? torsoUp, facing: facing)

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
        canvas.drawOutline()
        if isWandHeld { drawGlow() }
        canvas.writePixels(palette: palette, into: &pixels)
        return origin
    }

    /// `rasterize` for the hat alone, off her head and upright. `joints` holds one
    /// world position per joint in `WitchRig.hatJoints` order; the picture is
    /// centered on the first, the hat's base.
    public mutating func rasterizeHat(joints: [FixedPoint], facing: RagdollFacing,
                                      into pixels: inout [UInt8]) -> CellPosition {
        precondition(joints.count == 4 && pixels.count == Self.byteCount)
        canvas.clear()
        let origin = Self.originCell(around: joints[0])
        // By name, not from `hatJoints`: the first use of that static allocates.
        points[WitchRig.Joint.hatBase.rawValue] = canvas.point(joints[0], origin: origin)
        points[WitchRig.Joint.hatFront.rawValue] = canvas.point(joints[1], origin: origin)
        points[WitchRig.Joint.hatBack.rawValue] = canvas.point(joints[2], origin: origin)
        points[WitchRig.Joint.hatTip.rawValue] = canvas.point(joints[3], origin: origin)
        drawHat(facing: facing, torso: Frame(up: Point(x: 0, y: -Point.one), facing: facing))
        canvas.drawOutline()
        canvas.writePixels(palette: palette, into: &pixels)
        return origin
    }

    // MARK: - Setup and output

    /// Moves the joints into canvas units (64 per sub-pixel, y down) and returns
    /// the origin cell. It hangs on the root alone, so it does not jump as limbs
    /// swing.
    private mutating func readPoints(_ joints: [FixedPoint]) -> CellPosition {
        let origin = Self.originCell(around: joints[WitchRig.Joint.root.rawValue])
        var index = 0
        while index < joints.count {
            points[index] = canvas.point(joints[index], origin: origin)
            index += 1
        }
        return origin
    }

    /// The lower left cell of a picture centered on the cell of `center`.
    private static func originCell(around center: FixedPoint) -> CellPosition {
        CellPosition(x: (Int(center.x) >> 8) - width / pixelsPerCell / 2,
                     y: (Int(center.y) >> 8) - height / pixelsPerCell / 2)
    }

    private func point(_ joint: WitchRig.Joint) -> Point {
        points[joint.rawValue]
    }

    // MARK: - Body parts, in reference units

    private mutating func drawArm(elbow: WitchRig.Joint, hand: WitchRig.Joint, sleeve: Ramp, skin: Ramp) {
        addCapsule(point(.chest), point(elbow), 96, 83)
        paint(sleeve)
        addCapsule(point(elbow), point(hand), 77, 64)
        paint(sleeve.mid)
        addCapsule(point(hand), point(hand), 77, 77)
        paint(skin)
    }

    /// The toes follow the torso, not the shin: a bent standing knee would push
    /// a shin-perpendicular toe below the ground. The sole lies so far below the
    /// ankle that the outline under it is the lowest row of her box.
    private mutating func drawLeg(knee: WitchRig.Joint, foot: WitchRig.Joint, cloth: Ramp, boot: Ramp,
                                  torso: Frame) {
        let ankle = point(foot)
        addCapsule(point(.root), point(knee), 109, 90)
        paint(cloth)
        addCapsule(point(knee), ankle, 83, 70)
        paint(cloth.mid)
        let shin = Point.unit(point(knee) - ankle) ?? torso.up
        addCapsule(ankle.moved(along: shin, byReference: 179), ankle, 70, 70)
        paint(boot)
        addCapsule(torso.at(ankle, -51, -28), torso.at(ankle, 179, -28), 54, 54)
        paint(boot)
    }

    private mutating func drawTorso(_ torso: Frame) {
        let root = point(.root), chest = point(.chest)
        addCapsule(root, chest, 192, 186)
        paint(.cloth)
        addCapsule(torso.at(chest, -141, -19), torso.at(root, 141, 64), 38, 38)
        paint(.leather1)

        let hemDirection = Point.unit(point(.hemFront) - point(.hemBack)) ?? torso.forward
        let back = point(.hemBack).moved(along: hemDirection, byReference: -48)
        let front = point(.hemFront).moved(along: hemDirection, byReference: 48)
        let middle = torso.at(Point.midpoint(point(.hemBack), point(.hemFront)), 0, -38)
        let backNotch = torso.at(Point.midpoint(back, middle), 0, 96)
        let frontNotch = torso.at(Point.midpoint(middle, front), 0, 96)
        canvas.polygon[0] = torso.at(root, -192, 77)
        canvas.polygon[1] = back
        canvas.polygon[2] = backNotch
        canvas.polygon[3] = middle
        canvas.polygon[4] = frontNotch
        canvas.polygon[5] = front
        canvas.polygon[6] = torso.at(root, 192, 77)
        canvas.addPolygon(cornerCount: 7)
        paint(.cloth)
        addCapsule(torso.at(root, -64, -64), torso.at(backNotch, 0, 64), 32, 32)
        addCapsule(torso.at(root, 64, -64), torso.at(frontNotch, 0, 64), 32, 32)
        paint(.cloth1)

        addCapsule(torso.at(root, -192, 83), torso.at(root, 192, 83), 64, 64)
        paint(.leather1)
        stampBlock(torso.at(root, 32, 83), .buckle)
        addCapsule(torso.at(root, -166, 38), torso.at(root, -192, -150), 83, 83)
        paint(.green)
        stampBlock(torso.at(root, -166, 102), .leather2)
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
        clipShape(from: head, face, up: 58...FigureCanvas.unlimited)
        paint(.hair)
        // The eye: two blocks, 2 pixels apart so that they join.
        stampBlock(face.at(head, 122, 27), .outline)
        stampBlock(face.at(head, 122, -45), .outline)
        stampBlock(face.at(head, 128, -90), .skin2)
        stampBlock(face.at(head, 77, -128), .skin0)
    }

    private mutating func drawHat(facing: RagdollFacing, torso: Frame) {
        let base = point(.hatBase), tip = point(.hatTip)
        // The joints are already mirrored, so this forward is never negated.
        let forward = Point.unit(point(.hatFront) - point(.hatBack)) ?? torso.forward
        var up = facing == .right ? Point(x: forward.y, y: -forward.x) : Point(x: -forward.y, y: forward.x)
        if (tip - base).dot(up) < 0 { up = Point(x: -up.x, y: -up.y) }
        let hat = Frame(forward: forward, up: up)

        let middle = Point.midpoint(base, tip)
        canvas.polygon[0] = hat.at(base, -211, 38)
        canvas.polygon[1] = hat.at(middle, -134, 0)
        // Past the joint, so that the outline of the tip reaches the top of her box.
        canvas.polygon[2] = hat.at(tip, 0, 24)
        canvas.polygon[3] = hat.at(middle, 96, 0)
        canvas.polygon[4] = hat.at(base, 211, 38)
        canvas.addPolygon(cornerCount: 5)
        paint(.hat)
        canvas.addPolygon(cornerCount: 5)
        clipShape(from: base, hat, up: 90...166)
        paint(.leather1)
        stampBlock(hat.at(base, 38, 128), .buckle)
        addCapsule(point(.hatBack), base, 64, 90)
        addCapsule(base, point(.hatFront), 90, 64)
        paint(.hat)
    }

    private mutating func drawWand(_ torso: Frame) {
        let hand = point(.handNear), tip = point(.wandTip)
        let direction = Point.unit(tip - hand) ?? torso.up
        let butt = hand.moved(along: direction, byReference: -160)
        addCapsule(butt, tip, 48, 48)
        paint(.wood)
        addCapsule(butt, hand, 58, 58)
        paint(.leather1)
    }

    /// 5 by 5 pixels over everything else, without an outline.
    private mutating func drawGlow() {
        let center = point(.wandTip)
        var rowOffset = -2
        while rowOffset <= 2 {
            var columnOffset = -2
            while columnOffset <= 2 {
                let ink: Ink = switch abs(rowOffset) + abs(columnOffset) {
                case 0, 1: .glow2
                case 2: .glow1
                default: .glow0
                }
                stamp(center + Point(x: columnOffset * FigureCanvas.unitsPerPixel,
                                     y: rowOffset * FigureCanvas.unitsPerPixel), ink)
                columnOffset += 1
            }
            rowOffset += 1
        }
    }

    // MARK: - Shapes, in reference units

    /// `FigureCanvas.addCapsule` with radii in reference units.
    private mutating func addCapsule(_ start: Point, _ end: Point, _ startRadius: Int, _ endRadius: Int) {
        canvas.addCapsule(start, end, scaled(startRadius), scaled(endRadius))
    }

    /// `FigureCanvas.clipShape` with heights in reference units.
    private mutating func clipShape(from origin: Point, _ frame: Frame, up: ClosedRange<Int>) {
        canvas.clipShape(from: origin, frame.axes, up: scaled(up.lowerBound)...scaled(up.upperBound))
    }

    private mutating func paint(_ ramp: Ramp) {
        canvas.paint(FigureCanvas.Tones(dark: ramp.dark.rawValue, mid: ramp.mid.rawValue,
                                        light: ramp.light.rawValue))
    }

    private mutating func paint(_ ink: Ink) {
        paint(Ramp(dark: ink, mid: ink, light: ink))
    }

    private mutating func stamp(_ point: Point, _ ink: Ink) {
        canvas.stamp(point, ink.rawValue)
    }

    /// Paints the 2 by 2 pixels whose common corner is nearest to `point`: those
    /// from the pixel that holds the point half a pixel to its upper left.
    private mutating func stampBlock(_ point: Point, _ ink: Ink) {
        let side = FigureCanvas.unitsPerPixel
        let first = point - Point(x: side / 2, y: side / 2)
        stamp(first, ink)
        stamp(first + Point(x: side, y: 0), ink)
        stamp(first + Point(x: 0, y: side), ink)
        stamp(first + Point(x: side, y: side), ink)
    }
}

// MARK: - Geometry

/// A length in reference units, in canvas units: both are 256 per cell.
private func scaled(_ reference: Int) -> Int {
    Int(WitchRig.scaled(Int32(reference)))
}

/// The axes of one of her body parts, for offsets in reference units.
private struct Frame {
    let axes: FigureCanvas.Frame

    var forward: FigureCanvas.Point { axes.forward }
    var up: FigureCanvas.Point { axes.up }

    init(forward: FigureCanvas.Point, up: FigureCanvas.Point) {
        axes = FigureCanvas.Frame(forward: forward, up: up)
    }

    init(up: FigureCanvas.Point, facing: RagdollFacing) {
        axes = FigureCanvas.Frame(up: up, facing: facing)
    }

    func at(_ origin: FigureCanvas.Point, _ forwardOffset: Int, _ upOffset: Int) -> FigureCanvas.Point {
        axes.at(origin, scaled(forwardOffset), scaled(upOffset))
    }
}

private extension FigureCanvas.Point {
    /// `moved(along:by:)` with a distance in reference units.
    func moved(along direction: FigureCanvas.Point, byReference distance: Int) -> FigureCanvas.Point {
        moved(along: direction, by: scaled(distance))
    }
}

// MARK: - Colours

/// The palette. A higher number is a lighter tone.
private enum Ink: UInt8, CaseIterable {
    /// The first two are `FigureCanvas.emptyInk` and `outlineInk`.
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

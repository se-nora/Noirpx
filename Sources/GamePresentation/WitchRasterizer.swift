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
    public static let width = FigureCanvas.width
    public static let height = FigureCanvas.height
    public static let pixelsPerCell = FigureCanvas.pixelsPerCell
    public static let byteCount = FigureCanvas.byteCount

    /// Alpha is a class mark, not opacity: a glow or lit pixel is drawn fully
    /// opaque with its RGB as stored. Never blend with this alpha.
    public static let emptyAlpha = FigureCanvas.emptyAlpha
    public static let glowAlpha = FigureCanvas.glowAlpha
    public static let litAlpha = FigureCanvas.litAlpha

    private typealias Point = FigureCanvas.Point
    private typealias Frame = FigureCanvas.Frame

    /// Scratch, overwritten by every call. Points are in canvas units.
    private var points: [Point]
    private var canvas = FigureCanvas()
    /// RGBA per `Ink` raw value. Stored, so that no call initialises a static.
    private let palette: [SIMD4<UInt8>]

    public init() {
        points = Array(repeating: Point(x: 0, y: 0), count: WitchRig.Joint.allCases.count)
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
        canvas.clear()
        let origin = readPoints(joints)

        let root = point(.root), chest = point(.chest), head = point(.head)
        let torsoUp = Point.unit(chest - root) ?? Point(x: 0, y: -Point.one)
        let torso = Frame(up: torsoUp, facing: facing)
        let face = Frame(up: Point.unit(head - chest) ?? torsoUp, facing: facing)

        drawArm(elbow: .elbowFar, hand: .handFar, sleeve: .farArm, skin: .farSkin)
        drawLeg(knee: .kneeFar, foot: .footFar, cloth: .farArm, boot: .farBoot, torso: torso)
        drawLeg(knee: .kneeNear, foot: .footNear, cloth: .hat, boot: .leather, torso: torso)
        canvas.addCapsule(face.at(head, -115, 51), point(.hairTip), 166, 83)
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
        points[WitchRig.Joint.hatBase.rawValue] = FigureCanvas.point(joints[0], origin: origin)
        points[WitchRig.Joint.hatFront.rawValue] = FigureCanvas.point(joints[1], origin: origin)
        points[WitchRig.Joint.hatBack.rawValue] = FigureCanvas.point(joints[2], origin: origin)
        points[WitchRig.Joint.hatTip.rawValue] = FigureCanvas.point(joints[3], origin: origin)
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
            points[index] = FigureCanvas.point(joints[index], origin: origin)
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

    // MARK: - Body parts, in canvas units

    private mutating func drawArm(elbow: WitchRig.Joint, hand: WitchRig.Joint, sleeve: Ramp, skin: Ramp) {
        canvas.addCapsule(point(.chest), point(elbow), 96, 83)
        paint(sleeve)
        canvas.addCapsule(point(elbow), point(hand), 77, 64)
        paint(sleeve.mid)
        canvas.addCapsule(point(hand), point(hand), 77, 77)
        paint(skin)
    }

    /// The toes follow the torso, not the shin: a bent standing knee would push
    /// a shin-perpendicular toe below the ground.
    private mutating func drawLeg(knee: WitchRig.Joint, foot: WitchRig.Joint, cloth: Ramp, boot: Ramp,
                                  torso: Frame) {
        let ankle = point(foot)
        canvas.addCapsule(point(.root), point(knee), 109, 90)
        paint(cloth)
        canvas.addCapsule(point(knee), ankle, 83, 70)
        paint(cloth.mid)
        let shin = Point.unit(point(knee) - ankle) ?? torso.up
        canvas.addCapsule(ankle.moved(along: shin, by: 179), ankle, 70, 70)
        paint(boot)
        canvas.addCapsule(torso.at(ankle, -51, -16), torso.at(ankle, 179, -16), 54, 54)
        paint(boot)
    }

    private mutating func drawTorso(_ torso: Frame) {
        let root = point(.root), chest = point(.chest)
        canvas.addCapsule(root, chest, 192, 186)
        paint(.cloth)
        canvas.addCapsule(torso.at(chest, -141, -19), torso.at(root, 141, 64), 38, 38)
        paint(.leather1)

        let hemDirection = Point.unit(point(.hemFront) - point(.hemBack)) ?? torso.forward
        let back = point(.hemBack).moved(along: hemDirection, by: -48)
        let front = point(.hemFront).moved(along: hemDirection, by: 48)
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
        canvas.addCapsule(torso.at(root, -64, -64), torso.at(backNotch, 0, 64), 32, 32)
        canvas.addCapsule(torso.at(root, 64, -64), torso.at(frontNotch, 0, 64), 32, 32)
        paint(.cloth1)

        canvas.addCapsule(torso.at(root, -192, 83), torso.at(root, 192, 83), 64, 64)
        paint(.leather1)
        stamp(torso.at(root, 32, 83), .buckle)
        canvas.addCapsule(torso.at(root, -166, 38), torso.at(root, -192, -150), 83, 83)
        paint(.green)
        stamp(torso.at(root, -166, 102), .leather2)
    }

    private mutating func drawHead(_ face: Frame, torso: Frame) {
        let head = point(.head)
        canvas.addCapsule(torso.at(point(.chest), 0, 90), head, 58, 58)
        paint(.skin1)
        canvas.addCapsule(head, head, 218, 218)
        paint(.skin1)
        canvas.addCapsule(face.at(head, -32, 166), face.at(head, -192, 13), 96, 96)
        paint(.hair1)
        let crown = face.at(head, -19, 32)
        canvas.addCapsule(crown, crown, 224, 224)
        canvas.clipShape(from: head, face, up: 58...FigureCanvas.unlimited)
        paint(.hair)
        stamp(face.at(head, 122, 19), .outline)
        stamp(face.at(head, 122, -45), .outline)
        stamp(face.at(head, 128, -90), .skin2)
        stamp(face.at(head, 77, -128), .skin0)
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
        canvas.polygon[2] = tip
        canvas.polygon[3] = hat.at(middle, 96, 0)
        canvas.polygon[4] = hat.at(base, 211, 38)
        canvas.addPolygon(cornerCount: 5)
        paint(.hat)
        canvas.addPolygon(cornerCount: 5)
        canvas.clipShape(from: base, hat, up: 90...166)
        paint(.leather1)
        stamp(hat.at(base, 38, 128), .buckle)
        canvas.addCapsule(point(.hatBack), base, 64, 90)
        canvas.addCapsule(base, point(.hatFront), 90, 64)
        paint(.hat)
    }

    private mutating func drawWand(_ torso: Frame) {
        let hand = point(.handNear), tip = point(.wandTip)
        let direction = Point.unit(tip - hand) ?? torso.up
        let butt = hand.moved(along: direction, by: -160)
        canvas.addCapsule(butt, tip, 48, 48)
        paint(.wood)
        canvas.addCapsule(butt, hand, 58, 58)
        paint(.leather1)
    }

    /// 3 by 3 pixels over everything else, without an outline.
    private mutating func drawGlow() {
        let center = point(.wandTip)
        var rowOffset = -1
        while rowOffset <= 1 {
            var columnOffset = -1
            while columnOffset <= 1 {
                let ink: Ink = switch abs(rowOffset) + abs(columnOffset) {
                case 0: .glow2
                case 1: .glow1
                default: .glow0
                }
                stamp(center + Point(x: columnOffset * FigureCanvas.unitsPerPixel,
                                     y: rowOffset * FigureCanvas.unitsPerPixel), ink)
                columnOffset += 1
            }
            rowOffset += 1
        }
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

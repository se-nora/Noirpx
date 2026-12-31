import SimulationCore

/// What one creature kind looks like: the shapes that hang on its joints, and
/// their colours.
struct CreatureFigurePlan: Sendable {
    /// A point that goes along with a joint, offset in canvas units along the axes
    /// of the part it belongs to.
    struct Corner: Sendable {
        let joint, forward, up: Int
    }

    enum Shape: Sendable {
        case capsule(from: Corner, to: Corner, startRadius: Int, endRadius: Int)
        /// At most 8 corners.
        case polygon([Corner])
        case spot(Corner, radius: Int)
        /// A block of whole pixels, from the pixel that holds the corner forwards
        /// and up. Unlike a small spot it has the same size at every position.
        case mark(Corner, columns: Int, rows: Int)
    }

    /// The bone that turns a part. In the reference pose the axes of the part are
    /// level; from there they turn and mirror as the bone does.
    struct Bone: Sendable {
        let from, to: Int
        /// The reference direction from `from` to `to`, facing right with y up.
        let reference: FigureCanvas.Point
        /// Whether the up axis turns over rather than point down: the segments of a
        /// worm lie any way round, but its back stays on top.
        let isUpKept: Bool
    }

    struct Part: Sendable {
        let shape: Shape
        let tones: FigureCanvas.Tones
        /// Nil for a part that stays level.
        let bone: Bone?
    }

    /// Back to front.
    let parts: [Part]
    /// One colour per ink: as it is, frozen, and flashing from a hit.
    let normal, frozen, flash: [SIMD4<UInt8>]
    /// Per joint, how far from it the shapes and their outline can reach in canvas
    /// units, along each axis and whichever way the joints turn.
    private let reaches: [Int]

    var jointCount: Int { reaches.count }

    init(parts: [Part], colors: [SIMD4<UInt8>], jointCount: Int) {
        self.parts = parts
        normal = colors
        frozen = colors.map(Self.frozen)
        flash = colors.map { $0.w == FigureCanvas.emptyAlpha ? $0 : SIMD4(255, 255, 255, FigureCanvas.litAlpha) }
        reaches = Self.reaches(of: parts, jointCount: jointCount)
    }

    /// The plan of `kind`, built once.
    static func plan(for kind: Creature.Kind) -> CreatureFigurePlan {
        guard let plan = all[kind] else { preconditionFailure("no figure plan for \(kind)") }
        return plan
    }

    private static let all = Dictionary(uniqueKeysWithValues: Creature.Kind.allCases.map { kind in
        (kind, CreatureFigureShapes.plan(for: kind))
    })

    // MARK: - Reach

    /// The cells that hold every pixel of a figure with these world joints, its
    /// outline included. Some of them can be empty.
    func cells(around joints: [FixedPoint]) -> CellRect {
        precondition(joints.count == reaches.count, "one position per joint")
        var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
        for index in joints.indices where reaches[index] > 0 {
            let x = Int(joints[index].x), y = Int(joints[index].y)
            minX = min(minX, x - reaches[index])
            minY = min(minY, y - reaches[index])
            maxX = max(maxX, x + reaches[index])
            maxY = max(maxY, y + reaches[index])
        }
        return CellRect(minX: minX >> 8, minY: minY >> 8, maxX: maxX >> 8, maxY: maxY >> 8)
    }

    private static func reaches(of parts: [Part], jointCount: Int) -> [Int] {
        var reaches = [Int](repeating: 0, count: jointCount)
        /// A shape lies within the hull of its corners, each `radius` wide. The
        /// outline adds a pixel, rounding the axes less than 4 units.
        func reach(_ corner: Corner, radius: Int) {
            let square = corner.forward * corner.forward + corner.up * corner.up
            let distance = Int(IntegerMath.isqrt(UInt64(square))) + 1 + radius
            reaches[corner.joint] = max(reaches[corner.joint], distance + FigureCanvas.unitsPerPixel + 4)
        }
        for part in parts {
            switch part.shape {
            case .capsule(let start, let end, let startRadius, let endRadius):
                reach(start, radius: startRadius)
                reach(end, radius: endRadius)
            case .polygon(let corners):
                for corner in corners { reach(corner, radius: 0) }
            case .spot(let center, let radius):
                reach(center, radius: radius)
            case .mark(let corner, let columns, let rows):
                reach(corner, radius: max(columns, rows) * FigureCanvas.unitsPerPixel)
            }
        }
        return reaches
    }

    // MARK: - Colours

    /// More than half way to ice, and without a glow.
    private static func frozen(_ color: SIMD4<UInt8>) -> SIMD4<UInt8> {
        guard color.w != FigureCanvas.emptyAlpha else { return color }
        var ice = mixed(color, toward: SIMD4(170, 220, 255, 0), share: 141)
        ice.w = FigureCanvas.litAlpha
        return ice
    }

    /// The warm yellow a creature lights up in while it winds up.
    private static let windUpColor = SIMD4<UInt8>(255, 224, 80, 0)

    /// The outline of a creature whose wind-up has come to `progress` (1...256): it
    /// glows, at first half way to the colour and wholly in it at the end.
    static func windUpOutline(_ color: SIMD4<UInt8>, progress: Int) -> SIMD4<UInt8> {
        var glow = mixed(color, toward: windUpColor, share: 128 + progress / 2)
        glow.w = FigureCanvas.glowAlpha
        return glow
    }

    /// A colour inside that outline, which keeps its class mark.
    static func windUpTint(_ color: SIMD4<UInt8>, progress: Int) -> SIMD4<UInt8> {
        guard color.w != FigureCanvas.emptyAlpha else { return color }
        return mixed(color, toward: windUpColor, share: 40 + 100 * progress / 256)
    }

    /// `color` with `share` of 256 of its red, green and blue replaced by `target`'s.
    static func mixed(_ color: SIMD4<UInt8>, toward target: SIMD4<UInt8>, share: Int) -> SIMD4<UInt8> {
        func channel(_ from: UInt8, _ to: UInt8) -> UInt8 {
            UInt8((Int(from) * (256 - share) + Int(to) * share + 128) >> 8)
        }
        return SIMD4(channel(color.x, target.x), channel(color.y, target.y), channel(color.z, target.z), color.w)
    }
}

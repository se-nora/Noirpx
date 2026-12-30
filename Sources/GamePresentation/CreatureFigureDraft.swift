import SimulationCore

/// Builds the plan of one kind. Lengths are sixteenths of a cell and joints go by
/// their names, as in `CreatureFigure`; one picture pixel is 4 lengths wide.
struct CreatureFigureDraft {
    typealias Tones = FigureCanvas.Tones

    /// A joint, and an offset from it in the reference pose: forward, and up.
    struct Place: ExpressibleByStringLiteral {
        let joint: String
        let forward, up: Int

        init(_ joint: String, _ forward: Int, _ up: Int) {
            self.joint = joint
            self.forward = forward
            self.up = up
        }

        init(stringLiteral joint: String) {
            self.init(joint, 0, 0)
        }
    }

    /// What the offsets of a part turn with.
    enum Axis {
        /// The joint of the part's first place.
        case own
        /// The segment from the parent of this joint to it; for the root, the one
        /// to its first child.
        case joint(String)
        case level
    }

    enum Side: String {
        case near = "Near"
        case far = "Far"
    }

    /// The body colour lit from the upper left.
    let body: Tones
    /// The body colour in the shade behind the body, for far limbs.
    let shade: Tones
    /// The body colour for shapes too thin to have a dark side.
    let thin: Tones
    /// The body colour alone, for limbs in front of the body.
    let plain: Tones
    /// The body colour of an underside, for the seams between parts.
    let seam: Tones
    /// The darkest body colour, for lines and for what lies deepest.
    let crease: Tones

    private static let unit = 16
    private static let thinnest = 48

    private let kind: Creature.Kind
    private let anatomy: CreatureAnatomy
    private let bodyColor: SIMD4<UInt8>
    private var parts: [CreatureFigurePlan.Part] = []
    private var colors: [SIMD4<UInt8>]

    init(_ kind: Creature.Kind) {
        self.kind = kind
        anatomy = CreatureAnatomy.anatomy(for: kind)
        let packed = FixturePixels.creatureColor(kind: kind)
        bodyColor = Self.color(Int(packed & 255), Int(packed >> 8 & 255), Int(packed >> 16 & 255))
        // The empty and the outline ink come first.
        colors = [SIMD4(0, 0, 0, FigureCanvas.emptyAlpha), SIMD4(12, 9, 17, FigureCanvas.litAlpha)]
        body = Self.ramp(bodyColor, in: &colors)
        shade = Self.flat(Self.shaded(bodyColor, share: 192), in: &colors)
        crease = Self.flat(Self.shaded(bodyColor, share: 90), in: &colors)
        plain = Tones(dark: body.mid, mid: body.mid, light: body.mid)
        seam = Tones(dark: body.dark, mid: body.dark, light: body.dark)
        thin = Tones(dark: body.mid, mid: body.mid, light: body.light)
    }

    var plan: CreatureFigurePlan {
        CreatureFigurePlan(parts: parts, colors: colors, jointCount: anatomy.joints.count)
    }

    var jointNames: [String] { anatomy.joints.map(\.name) }

    func radius(of joint: String) -> Int {
        Int(anatomy.joints[index(joint)].radius) / Self.unit
    }

    // MARK: - Colours

    /// Three tones of a colour.
    mutating func ramp(_ red: Int, _ green: Int, _ blue: Int) -> Tones {
        Self.ramp(Self.color(red, green, blue), in: &colors)
    }

    /// One tone, for details and flat areas.
    mutating func flat(_ red: Int, _ green: Int, _ blue: Int) -> Tones {
        Self.flat(Self.color(red, green, blue), in: &colors)
    }

    /// One tone that shines in the dark.
    mutating func glow(_ red: Int, _ green: Int, _ blue: Int) -> Tones {
        var color = Self.color(red, green, blue)
        color.w = FigureCanvas.glowAlpha
        return Self.flat(color, in: &colors)
    }

    /// The body colour at `share` of 256 of its brightness, in three tones.
    mutating func darkBody(_ share: Int) -> Tones {
        Self.ramp(Self.shaded(bodyColor, share: share), in: &colors)
    }

    private static func ramp(_ color: SIMD4<UInt8>, in colors: inout [SIMD4<UInt8>]) -> Tones {
        let white = SIMD4<UInt8>(255, 255, 255, 0)
        return Tones(dark: ink(shaded(color, share: 154), in: &colors), mid: ink(color, in: &colors),
                     light: ink(CreatureFigurePlan.mixed(color, toward: white, share: 90), in: &colors))
    }

    private static func flat(_ color: SIMD4<UInt8>, in colors: inout [SIMD4<UInt8>]) -> Tones {
        let ink = ink(color, in: &colors)
        return Tones(dark: ink, mid: ink, light: ink)
    }

    private static func ink(_ color: SIMD4<UInt8>, in colors: inout [SIMD4<UInt8>]) -> UInt8 {
        colors.append(color)
        return UInt8(colors.count - 1)
    }

    private static func shaded(_ color: SIMD4<UInt8>, share: Int) -> SIMD4<UInt8> {
        CreatureFigurePlan.mixed(color, toward: SIMD4(0, 0, 0, 0), share: 256 - share)
    }

    private static func color(_ red: Int, _ green: Int, _ blue: Int) -> SIMD4<UInt8> {
        SIMD4(UInt8(red), UInt8(green), UInt8(blue), FigureCanvas.litAlpha)
    }

    // MARK: - Shapes

    /// With `isRaised` a seam one pixel wide sets it off from the parts behind it.
    mutating func capsule(_ start: Place, _ end: Place, _ startRadius: Int, _ endRadius: Int, _ tones: Tones,
                          along axis: Axis = .own, isRaised: Bool = false) {
        if isRaised { capsule(start, end, startRadius + 4, endRadius + 4, seam, along: axis) }
        add(.capsule(from: corner(start), to: corner(end), startRadius: Self.radius(startRadius),
                     endRadius: Self.radius(endRadius)), tones, axis, first: start)
    }

    mutating func polygon(_ places: [Place], _ tones: Tones, along axis: Axis = .own) {
        precondition((3...8).contains(places.count), "\(kind): a polygon has 3 to 8 corners")
        add(.polygon(places.map(corner)), tones, axis, first: places[0])
    }

    mutating func spot(_ place: Place, _ radius: Int, _ tones: Tones, along axis: Axis = .own,
                       isRaised: Bool = false) {
        if isRaised { spot(place, radius + 4, seam, along: axis) }
        add(.spot(corner(place), radius: Self.radius(radius)), tones, axis, first: place)
    }

    /// `columns` and `rows` count pixels.
    mutating func mark(_ place: Place, _ columns: Int, _ rows: Int, _ tones: Tones, along axis: Axis = .own) {
        add(.mark(corner(place), columns: columns, rows: rows), tones, axis, first: place)
    }

    /// The legs or arms of one side, each segment as thick as the anatomy has it
    /// plus `extra`.
    mutating func limbs(_ role: CreaturePartRole, _ side: Side, extra: Int = 0, _ tones: Tones) {
        for joint in anatomy.joints where joint.role == role && joint.name.contains(side.rawValue) {
            guard let parent = joint.parent else { preconditionFailure("\(joint.name) hangs from nothing") }
            capsule(Place(anatomy.joints[parent].name, 0, 0), Place(joint.name, 0, 0),
                    Int(joint.segmentRadius) / Self.unit + extra, Int(joint.radius) / Self.unit + extra, tones)
        }
    }

    private mutating func add(_ shape: CreatureFigurePlan.Shape, _ tones: Tones, _ axis: Axis, first: Place) {
        let bone: CreatureFigurePlan.Bone? = switch axis {
        case .own: self.bone(first.joint)
        case .joint(let name): self.bone(name)
        case .level: nil
        }
        parts.append(CreatureFigurePlan.Part(shape: shape, tones: tones, bone: bone))
    }

    private func bone(_ name: String) -> CreatureFigurePlan.Bone {
        let end = index(name)
        let pair: (from: Int, to: Int)
        if let parent = anatomy.joints[end].parent {
            pair = (parent, end)
        } else {
            guard let child = anatomy.joints.firstIndex(where: { $0.parent == end }) else {
                preconditionFailure("\(kind) has one joint only")
            }
            pair = (end, child)
        }
        let start = anatomy.joints[pair.from].referencePosition, tip = anatomy.joints[pair.to].referencePosition
        guard let reference = FigureCanvas.Point.unit(FigureCanvas.Point(x: Int(tip.x - start.x),
                                                                        y: Int(tip.y - start.y))) else {
            preconditionFailure("\(kind): no length from the parent to \(name)")
        }
        return CreatureFigurePlan.Bone(from: pair.from, to: pair.to, reference: reference,
                                       isUpKept: anatomy.plan == .worm)
    }

    private func corner(_ place: Place) -> CreatureFigurePlan.Corner {
        CreatureFigurePlan.Corner(joint: index(place.joint), forward: Self.unit * place.forward,
                                  up: Self.unit * place.up)
    }

    private func index(_ name: String) -> Int {
        guard let index = anatomy.joints.firstIndex(where: { $0.name == name }) else {
            preconditionFailure("\(kind) has no joint \(name)")
        }
        return index
    }

    private static func radius(_ length: Int) -> Int {
        max(unit * length, thinnest)
    }
}

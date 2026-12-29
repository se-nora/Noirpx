/// The drawing of one creature kind as numbers: one compact row per kind, which
/// `CreatureAnatomyBuilder` turns into joints.
///
/// Lengths are sixteenths of a cell, relative to the bottom centre of the
/// collision box, y up, facing right. One drawn pixel is four of them.
struct CreatureFigure: Sendable {
    struct Point: Sendable {
        let x: Int32
        let y: Int32
        let radius: Int32
        /// Half thickness of the segment that leads here, for a waist or a neck
        /// thinner than what it carries.
        let link: Int32

        init(_ x: Int32, _ y: Int32, _ radius: Int32, link: Int32? = nil) {
            self.x = x
            self.y = y
            self.radius = radius
            self.link = link ?? radius
        }
    }

    /// The near leg of a pair; the far one stands `farShift` further on.
    struct Leg: Sendable {
        let knee: Point
        let foot: Point

        init(_ knee: Point, _ foot: Point) {
            self.knee = knee
            self.foot = foot
        }
    }

    /// The part a creature attacks with.
    enum Mouth: Sendable {
        case jaw(Point)
        case spitter(Point)
        /// It attacks with its arms or by blowing up.
        case none
    }

    let plan: CreatureBodyPlan
    let strength: CreatureStrength
    let trunk: Point
    /// Trunk parts from the root on: backwards for a crawler, up to the chest for
    /// an upright.
    var spine: [Point] = []
    /// Nil for worms, whose root is the head.
    var head: Point?
    var mouth: Mouth = .none
    var legs: [Leg] = []
    var farShift: Int32 = 0
    /// Each inner array is a chain from its parent outwards.
    var armNear: [Point] = []
    var armFar: [Point] = []
    /// A tool beyond the near hand.
    var staff: [Point] = []
    var wingNear: [Point] = []
    var wingFar: [Point] = []
    var fins: [Point] = []
    var tail: [Point] = []
    var headHorns: [[Point]] = []
    var backHorns: [[Point]] = []
    var feelers: [[Point]] = []
    /// Radius of the last segment of a worm; those between taper to it.
    var tailRadius: Int32 = 0
    /// Distance walked in one cycle of the gait.
    var stride: Int32 = 32
    /// Steps of 1/256 turn that wings, fins or tail move on per tick.
    var beatRate = 0
    /// Reach of that beat to either side, in 1/256 turns.
    var beatReach = 0

    /// The one row of each kind.
    static func figure(for kind: Creature.Kind) -> CreatureFigure {
        switch kind {
        // Crawlers.
        case .crawler: // A low beetle.
            CreatureFigure(
                plan: .crawler, strength: .ordinary, trunk: Point(2, 22, 9),
                spine: [Point(-14, 21, 11, link: 8)], head: Point(17, 20, 7, link: 5), mouth: .jaw(Point(28, 13, 3)),
                legs: [Leg(Point(15, 17, 2), Point(23, 2, 2)), Leg(Point(8, 13, 2), Point(2, 2, 2)),
                       Leg(Point(-25, 16, 2), Point(-26, 2, 2))],
                farShift: 5)
        case .basher: // A bull with a heavy jaw on pillar legs.
            CreatureFigure(
                plan: .crawler, strength: .sturdy, trunk: Point(-6, 36, 17),
                spine: [Point(-22, 32, 14)], head: Point(18, 34, 12, link: 10), mouth: .jaw(Point(32, 20, 6)),
                legs: [Leg(Point(8, 20, 5), Point(6, 5, 5)), Leg(Point(-30, 19, 5), Point(-24, 5, 5))],
                farShift: 9, headHorns: [[Point(30, 50, 3)]], stride: 40)
        case .scuttler: // Flat, on many thin legs with high knees.
            CreatureFigure(
                plan: .crawler, strength: .frail, trunk: Point(1, 11, 5),
                spine: [Point(-9, 11, 5)], head: Point(10, 11, 4), mouth: .jaw(Point(18, 8, 2)),
                legs: [Leg(Point(14, 20, 2), Point(21, 2, 2)), Leg(Point(8, 20, 2), Point(14, 2, 2)),
                       Leg(Point(-15, 20, 2), Point(-18, 2, 2)), Leg(Point(-19, 17, 2), Point(-22, 2, 2))],
                farShift: 2, stride: 24)
        case .crystalstalker: // A small angular body between long folded legs, crystals on its back.
            CreatureFigure(
                plan: .crawler, strength: .sturdy, trunk: Point(1, 21, 6),
                spine: [Point(-9, 25, 6)], head: Point(10, 19, 5), mouth: .jaw(Point(18, 13, 2)),
                legs: [Leg(Point(20, 37, 2), Point(29, 2, 2)), Leg(Point(12, 37, 2), Point(19, 2, 2)),
                       Leg(Point(-24, 36, 2), Point(-28, 2, 2))],
                farShift: -4, backHorns: [[Point(-4, 44, 3)], [Point(-16, 42, 2)]], stride: 40)
        case .broodmaw: // A swollen abdomen dragged behind a small front.
            CreatureFigure(
                plan: .crawler, strength: .sturdy, trunk: Point(9, 23, 9),
                spine: [Point(-17, 29, 20, link: 9)], head: Point(22, 21, 7), mouth: .jaw(Point(33, 12, 3)),
                legs: [Leg(Point(28, 36, 2), Point(34, 2, 2)), Leg(Point(19, 37, 2), Point(24, 2, 2)),
                       Leg(Point(0, 13, 2), Point(-3, 2, 2))],
                farShift: 5)
        case .broodmite: // A round tick on short bowed legs.
            CreatureFigure(
                plan: .crawler, strength: .ordinary, trunk: Point(-4, 23, 13),
                head: Point(11, 16, 5), mouth: .jaw(Point(18, 9, 2)),
                legs: [Leg(Point(13, 11, 2), Point(17, 2, 2)), Leg(Point(6, 11, 2), Point(-1, 2, 2)),
                       Leg(Point(-20, 13, 2), Point(-19, 2, 2))],
                farShift: 4, stride: 24)
        case .cowardmite: // All ears.
            CreatureFigure(
                plan: .crawler, strength: .frail, trunk: Point(-4, 11, 5),
                head: Point(6, 13, 5), mouth: .jaw(Point(13, 9, 2)),
                legs: [Leg(Point(5, 9, 2), Point(4, 2, 2)), Leg(Point(-12, 9, 2), Point(-10, 2, 2))],
                farShift: 3, headHorns: [[Point(10, 29, 2)], [Point(0, 29, 2)]], stride: 16)
        case .splitling: // Half a creature: a head with legs and a raised tail.
            CreatureFigure(
                plan: .crawler, strength: .frail, trunk: Point(4, 12, 7),
                mouth: .jaw(Point(13, 7, 2)),
                legs: [Leg(Point(12, 9, 2), Point(9, 2, 2)), Leg(Point(-5, 9, 2), Point(-4, 2, 2))],
                farShift: 3, tail: [Point(-8, 13, 3), Point(-13, 24, 2)], stride: 16)
        case .minion: // A big horned head on a small body.
            CreatureFigure(
                plan: .crawler, strength: .frail, trunk: Point(-6, 13, 5),
                head: Point(8, 17, 7, link: 4), mouth: .jaw(Point(18, 9, 3)),
                legs: [Leg(Point(5, 10, 2), Point(2, 2, 2)), Leg(Point(-16, 10, 2), Point(-14, 2, 2))],
                farShift: 5, tail: [Point(-16, 18, 2), Point(-21, 27, 2)],
                headHorns: [[Point(3, 30, 2)]], stride: 24)

        // Hoppers.
        case .bounder: // A frog on folded thighs.
            CreatureFigure(
                plan: .hopper, strength: .ordinary, trunk: Point(-7, 18, 9),
                head: Point(8, 28, 7), mouth: .jaw(Point(18, 23, 3)),
                legs: [Leg(Point(5, 11, 4), Point(-8, 3, 3)), Leg(Point(11, 17, 2), Point(15, 2, 2))],
                farShift: 4)
        case .skitter: // A cricket with its knees above its back.
            CreatureFigure(
                plan: .hopper, strength: .frail, trunk: Point(-1, 11, 4),
                head: Point(7, 13, 4), mouth: .jaw(Point(13, 9, 2)),
                legs: [Leg(Point(-10, 25, 2), Point(-13, 2, 2)), Leg(Point(6, 6, 2), Point(6, 2, 2))],
                farShift: 4)

        // Winged.
        case .emberwing: // A small bird of prey with a long tail.
            CreatureFigure(
                plan: .winged, strength: .ordinary, trunk: Point(0, 20, 6),
                head: Point(10, 25, 5), mouth: .jaw(Point(19, 22, 2)),
                wingNear: [Point(-7, 32, 4), Point(-20, 40, 3)], wingFar: [Point(6, 35, 4), Point(14, 44, 3)],
                tail: [Point(-12, 13, 3), Point(-21, 6, 2)], beatRate: 10, beatReach: 22)
        case .spitling: // A floating bulb with a spout and stubby wings.
            CreatureFigure(
                plan: .winged, strength: .ordinary, trunk: Point(-5, 28, 14),
                head: Point(10, 30, 9), mouth: .spitter(Point(27, 28, 4)),
                wingNear: [Point(-14, 46, 3), Point(-25, 55, 2)], wingFar: [Point(2, 48, 3), Point(9, 58, 2)],
                tail: [Point(-19, 16, 4), Point(-26, 6, 2)], beatRate: 16, beatReach: 18)
        case .burstback: // A flying mine: three spikes on a broad back, swept wings.
            CreatureFigure(
                plan: .winged, strength: .sturdy, trunk: Point(-4, 26, 15),
                head: Point(17, 22, 9), mouth: .jaw(Point(32, 14, 4)),
                wingNear: [Point(-22, 30, 4), Point(-37, 22, 3)], wingFar: [Point(-20, 38, 4), Point(-36, 42, 3)],
                backHorns: [[Point(-18, 58, 3)], [Point(0, 61, 3)], [Point(18, 54, 3)]],
                beatRate: 9, beatReach: 16)
        case .turretmoth: // A moth pinned upright, all wing.
            CreatureFigure(
                plan: .winged, strength: .sturdy, trunk: Point(0, 30, 6),
                spine: [Point(-1, 12, 6)], head: Point(4, 43, 6), mouth: .spitter(Point(18, 41, 3)),
                wingNear: [Point(-17, 49, 5), Point(-26, 26, 5)], wingFar: [Point(18, 51, 5), Point(26, 28, 5)],
                headHorns: [[Point(13, 60, 2)], [Point(-4, 60, 2)]], beatRate: 3, beatReach: 8)
        case .healmender: // A small hovering body trailing long feelers.
            CreatureFigure(
                plan: .winged, strength: .ordinary, trunk: Point(-4, 36, 8),
                head: Point(8, 38, 7), mouth: .jaw(Point(17, 33, 2)),
                wingNear: [Point(-14, 48, 3), Point(-27, 52, 3)], wingFar: [Point(-2, 51, 3), Point(6, 60, 3)],
                tail: [Point(-13, 24, 4), Point(-16, 9, 2)],
                feelers: [[Point(20, 23, 2), Point(26, 7, 2)], [Point(8, 21, 2), Point(6, 5, 2)]],
                beatRate: 22, beatReach: 20)
        case .splitwing: // Two bodies in a row under wide bat wings.
            CreatureFigure(
                plan: .winged, strength: .ordinary, trunk: Point(5, 17, 7),
                spine: [Point(-12, 13, 8, link: 4)], head: Point(15, 21, 5), mouth: .jaw(Point(23, 15, 2)),
                wingNear: [Point(-9, 36, 3), Point(-28, 34, 3)], wingFar: [Point(13, 38, 3), Point(28, 40, 3)],
                beatRate: 12, beatReach: 20)

        // Uprights.
        case .chargeshade: // A hunched brute, knuckles low, horns forward.
            CreatureFigure(
                plan: .upright, strength: .ordinary, trunk: Point(-9, 25, 8),
                spine: [Point(1, 39, 13, link: 9)], head: Point(17, 39, 7),
                legs: [Leg(Point(0, 15, 4), Point(-5, 4, 4))], farShift: -12,
                armNear: [Point(8, 22, 4), Point(15, 9, 4)], armFar: [Point(18, 25, 4), Point(26, 13, 4)],
                headHorns: [[Point(29, 53, 3)], [Point(14, 58, 3)]], stride: 48)
        case .hexmage: // Tall and thin with a pointed hat and a staff.
            CreatureFigure(
                plan: .upright, strength: .ordinary, trunk: Point(-3, 40, 7),
                spine: [Point(-2, 60, 7)], head: Point(1, 74, 6),
                legs: [Leg(Point(3, 22, 5), Point(2, 4, 4))], farShift: -10,
                armNear: [Point(8, 50, 3), Point(18, 54, 3)], armFar: [Point(-10, 50, 3), Point(-8, 38, 3)],
                staff: [Point(24, 82, 2)],
                headHorns: [[Point(-1, 83, 5), Point(-7, 93, 2)]], stride: 56)
        case .summoner: // Squat, both arms raised to call.
            CreatureFigure(
                plan: .upright, strength: .sturdy, trunk: Point(-1, 20, 11),
                spine: [Point(0, 34, 9)], head: Point(2, 47, 6),
                legs: [Leg(Point(12, 11, 4), Point(5, 4, 4))], farShift: -10,
                armNear: [Point(-17, 35, 3), Point(-26, 51, 3)], armFar: [Point(17, 34, 3), Point(26, 49, 3)],
                headHorns: [[Point(-5, 60, 2)], [Point(10, 60, 2)]], stride: 32)

        case .slimeskimmer: // A fish with a tall back fin.
            CreatureFigure(
                plan: .finned, strength: .frail, trunk: Point(1, 14, 7),
                head: Point(10, 13, 5), mouth: .jaw(Point(19, 8, 2)),
                fins: [Point(-3, 28, 2), Point(1, 3, 2)], tail: [Point(-10, 13, 4), Point(-21, 20, 2)],
                beatRate: 8, beatReach: 16)
        case .suicidegrub: // A fat grub hunched over a fuse.
            CreatureFigure(
                plan: .grub, strength: .ordinary, trunk: Point(1, 21, 11),
                spine: [Point(-11, 15, 8), Point(-18, 9, 5)], head: Point(12, 14, 6),
                legs: [Leg(Point(15, 12, 2), Point(14, 2, 2)), Leg(Point(8, 12, 2), Point(3, 2, 2)),
                       Leg(Point(-10, 10, 2), Point(-11, 2, 2))],
                farShift: 3, backHorns: [[Point(-3, 38, 2), Point(4, 45, 2)]], stride: 16)

        // Worms.
        case .smallWorm:
            CreatureFigure(plan: .worm, strength: .ordinary, trunk: Point(0, 8, 7), tailRadius: 2)
        case .largeWorm:
            CreatureFigure(plan: .worm, strength: .massive, trunk: Point(0, 8, 8), tailRadius: 3)
        }
    }
}

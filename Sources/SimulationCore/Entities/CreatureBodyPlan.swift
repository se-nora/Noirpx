/// The build a creature kind shares with others: which parts it has besides
/// head and trunk, and how it moves them.
public enum CreatureBodyPlan: CaseIterable, Sendable {
    /// Legs under a low body, and a jaw.
    case crawler
    /// Strong hind legs that throw it forward, and a jaw.
    case hopper
    /// Wings, and a jaw or a spitter.
    case winged
    /// Two legs and two arms.
    case upright
    /// Fins, a tail and a jaw.
    case finned
    /// A row of soft trunk parts on short legs.
    case grub
    /// Nothing but segments, the head first.
    case worm
}

/// How much force the joints of a kind withstand.
public enum CreatureStrength: CaseIterable, Sendable {
    case frail, ordinary, sturdy, massive

    /// Basic shots that part a joint of this strength.
    func basicShots(isThick: Bool) -> Int {
        switch self {
        case .frail: 1
        case .ordinary: isThick ? 2 : 1
        case .sturdy: isThick ? 3 : 2
        case .massive: isThick ? 10 : 6
        }
    }
}

/// What the segment that ends at a joint is.
public enum CreaturePartRole: CaseIterable, Sendable {
    case trunk, neck, spine
    case leg, arm, staff, wing, fin, tail
    case jaw, spitter, feeler
    /// Horns, ears, spikes, crystals and hats: they follow the part they sit on.
    case horn
    case wormSegment

    /// Parting one of these kills, so a living creature keeps them.
    var isVital: Bool {
        switch self {
        case .trunk, .neck, .spine: true
        case .leg, .arm, .staff, .wing, .fin, .tail, .jaw, .spitter, .feeler, .horn, .wormSegment: false
        }
    }

    /// Whether an attack needs the end of this part.
    var hasWorkingEnd: Bool {
        switch self {
        case .jaw, .spitter, .arm, .feeler: true
        case .trunk, .neck, .spine, .leg, .staff, .wing, .fin, .tail, .horn, .wormSegment: false
        }
    }
}

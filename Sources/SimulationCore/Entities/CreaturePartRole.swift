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

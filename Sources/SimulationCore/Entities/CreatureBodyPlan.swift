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

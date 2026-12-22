/// The side of the line upper-lower on which a limb's middle joint stays:
/// forward for a knee, backward for an elbow.
public enum RagdollBendDirection: Equatable, Sendable {
    case forward, backward

    /// +1 for forward, -1 for backward.
    var sign: Int64 { self == .forward ? 1 : -1 }
}

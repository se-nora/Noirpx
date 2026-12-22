/// The way a ragdoll looks. Bend limits mirror with it.
public enum RagdollFacing: Equatable, Sendable {
    case right, left

    /// +1 for right, -1 for left.
    var sign: Int64 { self == .right ? 1 : -1 }
}

/// Why `RagdollRig.init` refused its data. Integer payloads named `joint`, `rod`
/// and `bendLimit` are indices into the arrays given to the initializer.
public enum RagdollRigError: Error, Equatable, Sendable {
    case noJoints
    case duplicateJointName(String)
    case rodJointMissing(rod: Int, name: String)
    case rodJoinsJointToItself(rod: Int)
    /// The reference pose puts both ends of the rod in the same place.
    case rodHasNoLength(rod: Int)
    case bendLimitJointMissing(bendLimit: Int, name: String)
    case bendLimitRepeatsJoint(bendLimit: Int)
    /// The limit's middle joint is a joint of an earlier limit. Consecutive
    /// limits along one chain, (a, b, c) with (b, c, d), are refused in either
    /// order: correcting one would disturb the other.
    case bendLimitMiddleInEarlierLimit(bendLimit: Int)
    /// The reference pose has the middle joint on the wrong side, or the upper
    /// and lower joints in one place or closer than the minimum span.
    case bendLimitBrokenByReferencePose(bendLimit: Int)
    case invalidInverseMass(joint: Int)
    case invalidGroundRadius(joint: Int)
    case invalidStiffness(rod: Int)
    case invalidMinimumSpan(bendLimit: Int)
    case referencePositionOutOfBounds(joint: Int)
    case speedCapOutOfRange(Int32)
    /// Gravity too weak, or speed cap too low, for a resting body to wake.
    case gravityTooWeak(Int32)
    /// Gravity is not a multiple of `substeps` squared.
    case gravityNotDivisible(Int32)
    case tuningOutOfRange(field: String)
}

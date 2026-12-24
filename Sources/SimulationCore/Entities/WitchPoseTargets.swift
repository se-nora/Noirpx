/// The anchors one witch pose is solved from, Q8, facing right.
struct WitchPoseTargets: Equatable, Sendable {
    /// How far the root sits below its reference height, without step or
    /// landing impulses.
    var baseDip: Int32
    /// Relative to the box origin.
    var footNear: FixedPoint
    var footFar: FixedPoint
    /// Relative to the chest.
    var handNear: FixedPoint
    var handFar: FixedPoint
}

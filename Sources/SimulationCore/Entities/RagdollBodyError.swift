/// Why a `RagdollBody` call was refused. A refused call changes nothing.
public enum RagdollBodyError: Error, Equatable, Sendable {
    /// `drive` was given an index outside the rig's joints.
    case unknownJoint(Int)
    case poseJointCountMismatch(expected: Int, actual: Int)
    /// A pose or drive target puts the joint outside `Simulation.coordinateBounds`.
    case positionOutOfBounds(joint: Int)
    /// `release` was called on a body without a driven joint.
    case noDrivenJoint
    case anchorOutOfBounds(CellPosition)
    case anchorBlocked(CellPosition)
}

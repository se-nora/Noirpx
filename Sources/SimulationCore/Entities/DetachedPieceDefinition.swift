/// What makes a `DetachedPiece`: its rig and which witch joints it starts from.
struct DetachedPieceDefinition: Equatable, Sendable {
    let rig: RagdollRig
    /// One per joint of `rig`, in the same order.
    let sourceJoints: [WitchRig.Joint]

    /// The witch's hat, held in shape by a rod between every two joints.
    static let hat = DetachedPieceDefinition(rig: WitchRig.hatRig, sourceJoints: WitchRig.hatJoints)
}

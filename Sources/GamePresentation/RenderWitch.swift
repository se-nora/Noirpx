import SimulationCore

/// The witch's body as a frame publishes it: a copy of a run's `WitchBody`.
public struct RenderWitch: Equatable, Sendable {
    /// World positions in Q8, in `WitchRig.Joint` order.
    public internal(set) var joints: [FixedPoint]
    public let facing: RagdollFacing
    public let isHatWorn: Bool
    public let isWandHeld: Bool
    /// `WitchBody.discontinuityCount`: only two frames with the same count are
    /// interpolated.
    public let discontinuityCount: UInt64
    /// Her hat while it is off her head; nil while she wears it.
    public internal(set) var freeHat: RenderFreeHat?

    public init(_ body: WitchBody) {
        // Element by element: a shared buffer would make the body's next step allocate.
        self.init(joints: body.positions.map { $0 }, facing: body.facing, isHatWorn: body.isHatWorn,
                  isWandHeld: body.isWandHeld, discontinuityCount: body.discontinuityCount,
                  freeHat: RenderFreeHat(body.hat))
    }

    init(joints: [FixedPoint], facing: RagdollFacing, isHatWorn: Bool, isWandHeld: Bool,
         discontinuityCount: UInt64, freeHat: RenderFreeHat? = nil) {
        self.joints = joints
        self.facing = facing
        self.isHatWorn = isHatWorn
        self.isWandHeld = isWandHeld
        self.discontinuityCount = discontinuityCount
        self.freeHat = freeHat
    }
}

/// The witch's hat off her head, as a frame publishes it: a copy of `WitchBody.hat`.
public struct RenderFreeHat: Equatable, Sendable {
    /// World positions in Q8, in `WitchRig.hatJoints` order.
    public internal(set) var joints: [FixedPoint]
    public let facing: RagdollFacing
    /// `DetachedPiece.discontinuityCount`: only two frames with the same count are
    /// interpolated.
    public let discontinuityCount: UInt64

    /// nil while the piece is worn.
    init?(_ piece: DetachedPiece) {
        guard piece.isFree else { return nil }
        // Element by element, as for the body's joints.
        self.init(joints: piece.positions.map { $0 }, facing: piece.facing,
                  discontinuityCount: piece.discontinuityCount)
    }

    init(joints: [FixedPoint], facing: RagdollFacing, discontinuityCount: UInt64) {
        self.joints = joints
        self.facing = facing
        self.discontinuityCount = discontinuityCount
    }
}

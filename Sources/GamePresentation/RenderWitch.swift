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

    public init(_ body: WitchBody) {
        // Element by element: a shared buffer would make the body's next step allocate.
        self.init(joints: body.positions.map { $0 }, facing: body.facing, isHatWorn: body.isHatWorn,
                  isWandHeld: body.isWandHeld, discontinuityCount: body.discontinuityCount)
    }

    init(joints: [FixedPoint], facing: RagdollFacing, isHatWorn: Bool, isWandHeld: Bool,
         discontinuityCount: UInt64) {
        self.joints = joints
        self.facing = facing
        self.isHatWorn = isHatWorn
        self.isWandHeld = isWandHeld
        self.discontinuityCount = discontinuityCount
    }
}

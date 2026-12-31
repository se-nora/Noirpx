/// The witch's two-bone chains, solved with integer inverse kinematics in the
/// units of the pose tables (`WitchRig.referenceHeight`).
enum WitchLimb {
    case legNear, legFar, armNear, armFar
    /// From the near elbow to the near hand, with the wand tip as middle joint.
    case wand

    /// Squared Q8 distance from the upper to the middle joint in the reference pose.
    private var upperSquared: Int64 {
        switch self {
        case .legNear: 200_840
        case .legFar: 201_546
        case .armNear: 84_800
        case .armFar: 83_200
        case .wand: 240_041
        }
    }

    /// Squared Q8 distance from the middle to the lower joint in the reference pose.
    private var lowerSquared: Int64 {
        switch self {
        case .legNear: 200_456
        case .legFar: 200_458
        case .armNear: 65_344
        case .armFar: 65_600
        case .wand: 86_489
        }
    }

    /// +1 puts the middle joint on the knee side, -1 on the elbow side.
    private var side: Int64 {
        switch self {
        case .legNear, .legFar, .wand: 1
        case .armNear, .armFar: -1
        }
    }

    /// The middle joint of the chain from `upper` to `lower`, which must differ.
    func middle(upper: FixedPoint, lower: FixedPoint) -> FixedPoint {
        let line = RagdollVector(from: upper, to: lower)
        let spanSquared = line.x * line.x + line.y * line.y
        precondition(spanSquared > 0, "a limb needs a direction")
        let along = upperSquared - lowerSquared + spanSquared
        let heightSquared = max(0, 4 * upperSquared * spanSquared - along * along)
        let across = side * Int64(IntegerMath.isqrt(UInt64(heightSquared)))
        let divisor = 2 * spanSquared
        let x = IntegerMath.roundedDivide(line.x * along - line.y * across, by: divisor)
        let y = IntegerMath.roundedDivide(line.y * along + line.x * across, by: divisor)
        return upper + FixedPoint(x: Int32(x), y: Int32(y))
    }
}

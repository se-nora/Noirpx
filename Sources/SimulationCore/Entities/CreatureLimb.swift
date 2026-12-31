/// A two-bone chain of a creature's leg, solved with integer inverse kinematics
/// for any pair of lengths.
struct CreatureLimb: Equatable, Sendable {
    /// Squared Q8 lengths of the two bones in the reference pose.
    let upperSquared: Int64
    let lowerSquared: Int64
    /// The side of the line from the upper to the lower joint on which the
    /// middle joint lies.
    let bend: RagdollBendDirection

    /// Takes the lengths and the bend from the reference pose.
    init(upper: FixedPoint, middle: FixedPoint, lower: FixedPoint) {
        let first = RagdollVector(from: upper, to: middle)
        let second = RagdollVector(from: middle, to: lower)
        let span = RagdollVector(from: upper, to: lower)
        upperSquared = first.x * first.x + first.y * first.y
        lowerSquared = second.x * second.x + second.y * second.y
        bend = span.cross(first) >= 0 ? .forward : .backward
    }

    /// Both joints of the chain hung from `upper`, with the lower one at `target`
    /// or, where the bones cannot span that, as near to it as they can.
    func solve(upper: FixedPoint, target: FixedPoint) -> (middle: FixedPoint, lower: FixedPoint) {
        let lower = upper + reachable(RagdollVector(from: upper, to: target))
        let line = RagdollVector(from: upper, to: lower)
        let spanSquared = line.x * line.x + line.y * line.y
        let along = upperSquared - lowerSquared + spanSquared
        let heightSquared = max(0, 4 * upperSquared * spanSquared - along * along)
        let across = bend.sign * Int64(IntegerMath.isqrt(UInt64(heightSquared)))
        let divisor = 2 * spanSquared
        let x = IntegerMath.roundedDivide(line.x * along - line.y * across, by: divisor)
        let y = IntegerMath.roundedDivide(line.y * along + line.x * across, by: divisor)
        return (upper + FixedPoint(x: Int32(x), y: Int32(y)), lower)
    }

    /// The longest and the shortest distance over which the bones are stretched. The
    /// margins keep rounding from asking for more than that.
    private var longest: Int64 {
        Int64(IntegerMath.isqrt(UInt64(upperSquared))) + Int64(IntegerMath.isqrt(UInt64(lowerSquared))) - 2
    }
    private var shortest: Int64 {
        abs(Int64(IntegerMath.isqrt(UInt64(upperSquared))) - Int64(IntegerMath.isqrt(UInt64(lowerSquared)))) + 16
    }

    /// How far to one side the lower joint gets when it is `height` below the
    /// upper one: from `nearest`, 0 unless the bones are too unequal to fold up
    /// that far, to `farthest`. Nil if the height is out of reach.
    func sidewaysReach(height: Int) -> (nearest: Int, farthest: Int)? {
        let squared = Int64(height) * Int64(height)
        guard squared < longest * longest else { return nil }
        // Rounded up, so that `nearest` itself is within reach.
        let nearest = squared < shortest * shortest
            ? Int(IntegerMath.isqrt(UInt64(shortest * shortest - squared))) + 1 : 0
        return (nearest, Int(IntegerMath.isqrt(UInt64(longest * longest - squared))))
    }

    /// How far straight up `upper` can go with the lower joint still at `target`;
    /// 0 if the target is too far to the side, or if `upper` is already that high.
    func room(above upper: FixedPoint, target: FixedPoint) -> Int {
        let aside = Int64(target.x - upper.x)
        guard abs(aside) < longest else { return 0 }
        let highest = Int64(target.y) + Int64(IntegerMath.isqrt(UInt64(longest * longest - aside * aside)))
        return max(0, Int(highest - Int64(upper.y)))
    }

    /// `line` with its length brought into what the bones can span.
    private func reachable(_ line: RagdollVector) -> FixedPoint {
        let length = line.length
        let reach = min(max(length, shortest), longest)
        if reach == length { return FixedPoint(x: Int32(line.x), y: Int32(line.y)) }
        if abs(line.y) < reach {
            // Keep the height, so that a foot on the ground slides instead of
            // lifting off or sinking in.
            let across = Int64(IntegerMath.isqrt(UInt64(reach * reach - line.y * line.y)))
            return FixedPoint(x: Int32(line.x < 0 ? -across : across), y: Int32(line.y))
        }
        let vector = line.scaled(by: reach, over: length)
        return FixedPoint(x: Int32(vector.x), y: Int32(vector.y))
    }
}

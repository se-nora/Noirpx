/// A Q8 displacement or velocity in Int64, wide enough for the products of
/// in-bounds distances.
struct RagdollVector: Equatable, Sendable {
    var x: Int64
    var y: Int64

    init(x: Int64, y: Int64) {
        self.x = x
        self.y = y
    }

    init(from start: FixedPoint, to end: FixedPoint) {
        x = Int64(end.x) - Int64(start.x)
        y = Int64(end.y) - Int64(start.y)
    }

    private var lengthSquared: Int64 { x * x + y * y }

    /// Floor of the length.
    var length: Int64 { Int64(IntegerMath.isqrt(UInt64(lengthSquared))) }

    /// Positive when `other` points to the left of this vector (y up).
    func cross(_ other: RagdollVector) -> Int64 { x * other.y - y * other.x }

    /// This vector shortened to at most `cap`, keeping its direction.
    func clampedLength(to cap: Int64) -> RagdollVector {
        guard lengthSquared > cap * cap else { return self }
        let divisor = length + 1
        return RagdollVector(x: x * cap / divisor, y: y * cap / divisor)
    }

    /// This vector times `numerator / denominator`, each component rounded.
    func scaled(by numerator: Int64, over denominator: Int64) -> RagdollVector {
        RagdollVector(x: IntegerMath.roundedDivide(x * numerator, by: denominator),
                      y: IntegerMath.roundedDivide(y * numerator, by: denominator))
    }
}

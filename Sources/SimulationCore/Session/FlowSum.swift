/// Whole-cell displacement totals of the liquid moves credited to one chunk.
struct FlowSum: Equatable {
    var dx = 0
    var dy = 0
    var count = 0

    mutating func add(_ other: FlowSum) {
        dx += other.dx
        dy += other.dy
        count += other.count
    }

    /// The mean of the totals; `count` must be positive.
    var velocity: FlowVelocity {
        FlowVelocity.mean(sumDX: dx, sumDY: dy, count: count)
    }
}

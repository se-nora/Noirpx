/// Mean displacement of the liquid cells that moved in one chunk during one tick,
/// in Q8 cells per tick (256 = one cell per tick; positive x = right, positive
/// y = up, matching `CellPosition`).
///
/// Each component is clamped to `±maximumMagnitudeQ8`. A separate type from the
/// audio `CellVelocity` (whole cells, Int8).
public struct FlowVelocity: Equatable, Hashable, Sendable {
    /// Horizontal component, Q8 cells per tick.
    public var dx: Int16
    /// Vertical component, Q8 cells per tick.
    public var dy: Int16

    public init(dx: Int16, dy: Int16) {
        self.dx = dx
        self.dy = dy
    }

    /// No flow.
    public static let zero = FlowVelocity(dx: 0, dy: 0)

    /// Largest magnitude of either component: 8 cells per tick in Q8.
    public static let maximumMagnitudeQ8: Int16 = 2048

    /// Whether both components lie within `±maximumMagnitudeQ8`, the range
    /// `mean` produces. Restored state outside it is invalid.
    var isWithinBounds: Bool {
        Self.isWithinBounds(dx) && Self.isWithinBounds(dy)
    }

    /// Mean of `count` whole-cell displacements summing to (`sumDX`, `sumDY`):
    /// `(sum * 256) / count` per component, truncating toward zero, then clamped
    /// to `±maximumMagnitudeQ8`. `count` must be positive.
    public static func mean(sumDX: Int, sumDY: Int, count: Int) -> FlowVelocity {
        precondition(count > 0, "FlowVelocity.mean needs at least one move")
        return FlowVelocity(
            dx: clampedQ8(sumDX * 256 / count),
            dy: clampedQ8(sumDY * 256 / count))
    }

    private static func clampedQ8(_ value: Int) -> Int16 {
        let limit = Int(maximumMagnitudeQ8)
        return Int16(min(max(value, -limit), limit))
    }

    private static func isWithinBounds(_ component: Int16) -> Bool {
        component >= -maximumMagnitudeQ8 && component <= maximumMagnitudeQ8
    }
}

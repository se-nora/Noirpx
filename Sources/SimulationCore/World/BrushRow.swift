/// One row of a brush footprint: every cell `x` in the range at height `y`.
public struct BrushRow: Equatable, Sendable {
    public let y: Int
    public let x: ClosedRange<Int>

    public init(y: Int, x: ClosedRange<Int>) {
        self.y = y
        self.x = x
    }
}

/// Deterministic vertical motion state stored alongside one material cell.
public struct MaterialMotionState: Equatable, Sendable {
    public var velocityYQ8: Int32
    public var travelRemainderQ8: Int32

    public init(velocityYQ8: Int32 = 0, travelRemainderQ8: Int32 = 0) {
        self.velocityYQ8 = velocityYQ8
        self.travelRemainderQ8 = travelRemainderQ8
    }

    public static let zero = MaterialMotionState()

    /// Sub-cell travel a stored cell may hold: less than one cell either way.
    static let travelRemainderRangeQ8: ClosedRange<Int32> = -255...255
}

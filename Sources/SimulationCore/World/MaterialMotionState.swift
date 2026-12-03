/// Deterministic vertical motion state stored alongside one material cell.
public struct MaterialMotionState: Equatable, Sendable {
    public var velocityYQ8: Int32
    public var travelRemainderQ8: Int32

    public init(velocityYQ8: Int32 = 0, travelRemainderQ8: Int32 = 0) {
        self.velocityYQ8 = velocityYQ8
        self.travelRemainderQ8 = travelRemainderQ8
    }

    public static let zero = MaterialMotionState()
}

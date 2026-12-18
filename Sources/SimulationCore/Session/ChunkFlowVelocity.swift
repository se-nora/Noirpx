/// One chunk's entry in the published flow field.
public struct ChunkFlowVelocity: Equatable, Hashable, Sendable {
    public var position: ChunkPosition
    public var velocity: FlowVelocity

    public init(position: ChunkPosition, velocity: FlowVelocity) {
        self.position = position
        self.velocity = velocity
    }
}

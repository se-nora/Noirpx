/// One requester's wish for a path, submitted to `Pathfinder.step` every tick.
public struct PathRequest: Sendable, Equatable {
    public let requesterId: UInt64
    public let start: CellPosition
    public let goal: CellPosition
    /// Highest acceptable route cost, in the units of `PathResult.totalCost`.
    public let costLimit: Int
    public let movementMode: CreatureSpecies.MovementMode

    public init(requesterId: UInt64, start: CellPosition, goal: CellPosition, costLimit: Int,
                movementMode: CreatureSpecies.MovementMode) {
        precondition(costLimit >= 0 && costLimit < 1 << 39, "path cost limit out of range")
        self.requesterId = requesterId
        self.start = start
        self.goal = goal
        self.costLimit = costLimit
        self.movementMode = movementMode
    }
}

/// What the pathfinder currently knows for one requester.
public struct PathResult: Sendable, Equatable {
    public enum Status: Sendable, Equatable {
        /// The per-tick cap stopped the search; `path` is the best prefix so far.
        case searching
        case found
        case unreachable
    }

    public let requesterId: UInt64
    public let status: Status
    /// Tile centers, start tile first. Nil when unreachable or nothing is
    /// expanded yet.
    public let path: [CellPosition]?
    /// Cost of `path`, 0 when it is nil.
    public let totalCost: Int
    /// Nodes this search has expanded over all its ticks.
    public let expandedNodes: Int
}

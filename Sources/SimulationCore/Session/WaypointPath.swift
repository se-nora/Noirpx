/// Pathfinder tile centres, start tile first. Session-only.
public struct WaypointPath: Sendable, Equatable {
    public static let replanEveryTicks = Pathfinder.replanWindowTicks
    /// Chebyshev distance from the held goal to the target that re-goals early.
    public static let earlyReplanCells = 16
    /// 24 open orthogonal tile steps.
    public static let searchCostLimit = 24_000
    public static let abandonPauseTicks = 16
    /// Largest height difference at which a waypoint counts as level with the
    /// follower. A path with a waypoint further from its start row is rejected.
    static let verticalReachCells = 12

    public let waypoints: [CellPosition]
    /// Target being walked to. The index of the last waypoint aims at `goal`.
    public internal(set) var currentIndex: Int
    public let goal: CellPosition
    public let lastPathRequestTick: UInt64

    /// Starts past waypoint 0, which is the start tile; a one-waypoint path
    /// starts (and ends) at 0.
    public init(waypoints: [CellPosition], goal: CellPosition, lastPathRequestTick: UInt64) {
        precondition(!waypoints.isEmpty, "a waypoint path needs its start tile")
        self.waypoints = waypoints
        currentIndex = min(1, waypoints.count - 1)
        self.goal = goal
        self.lastPathRequestTick = lastPathRequestTick
    }
}

/// The held goal and request state of a path follower. Session-only.
public struct PathGoal: Sendable, Equatable {
    public internal(set) var goal: CellPosition
    public internal(set) var lastPathRequestTick: UInt64
    /// The last result was `.searching`.
    public internal(set) var searching: Bool
    /// The follower gave up; the next request turns this into a pause.
    public internal(set) var stalled: Bool
    public internal(set) var pausedUntilTick: UInt64
}

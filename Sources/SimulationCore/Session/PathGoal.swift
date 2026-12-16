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

/// Capped, resumable, deterministic A* over a coarse navigation grid.
///
/// Call `step` once per tick with every live requester. Searches that do not fit
/// the per-tick node budget continue on later ticks, longest waiting first.
public struct Pathfinder: Sendable {
    public static let defaultMaxSearchNodesPerTick = 250
    /// Ticks a finished result is reused for the same requester and goal tile.
    public static let replanWindowTicks = 8

    private struct RequesterState: Sendable {
        var goalTile: Int
        /// Nil when there is no unfinished search. Kept when a goal change
        /// restarts the search, so the requester keeps its place.
        var waitingSinceTick: UInt64?
        var search: PathSearch?
        var finished: PathResult?
        var finishedTick: UInt64
    }

    public let maxSearchNodesPerTick: Int
    public private(set) var expandedNodesLastStep = 0
    private var grid: NavigationGrid
    /// Only looked up and filtered: ordered decisions come from sorted arrays.
    private var states: [UInt64: RequesterState] = [:]
    private var previousTick: UInt64?

    public init(origin: CellPosition, cellWidth: Int, cellHeight: Int,
                maxSearchNodesPerTick: Int = Pathfinder.defaultMaxSearchNodesPerTick) {
        precondition(maxSearchNodesPerTick >= 0, "node budget must not be negative")
        self.maxSearchNodesPerTick = maxSearchNodesPerTick
        grid = NavigationGrid(origin: origin, cellWidth: cellWidth, cellHeight: cellHeight)
    }

    /// Runs one tick and returns one result per request, ascending by requester
    /// id. A requester missing from `requests` loses its search and cached result.
    public mutating func step(tick: UInt64, requests: [PathRequest],
                              materialAt: (CellPosition) -> Material) -> [PathResult] {
        precondition(previousTick.map { tick > $0 } ?? true, "pathfinder ticks must increase")
        previousTick = tick
        let ordered = requests.sorted { $0.requesterId < $1.requesterId }
        precondition(zip(ordered, ordered.dropFirst()).allSatisfy { $0.requesterId < $1.requesterId },
                     "requester ids must be unique")
        let present = Set(ordered.map(\.requesterId))
        states = states.filter { present.contains($0.key) }

        for request in ordered {
            update(for: request, tick: tick)
        }
        serve(ordered, tick: tick, materialAt: materialAt)

        return ordered.map { request in
            let id = request.requesterId
            if let finished = states[id]?.finished { return finished }
            if let partial = states[id]?.search?.result(requesterId: id, grid: grid) { return partial }
            // No state: the start or goal is outside the region.
            return PathResult(requesterId: id, status: .unreachable, path: nil, totalCost: 0,
                              expandedNodes: 0)
        }
    }

    /// Keeps, reuses or replaces the requester's state for this request.
    private mutating func update(for request: PathRequest, tick: UInt64) {
        let id = request.requesterId
        guard let startTile = grid.tileIndex(containing: request.start),
              let goalTile = grid.tileIndex(containing: request.goal) else {
            states[id] = nil
            return
        }
        if let state = states[id], state.goalTile == goalTile {
            if state.search != nil { return }
            if tick < state.finishedTick + UInt64(Self.replanWindowTicks) { return }
        }
        let search = PathSearch(startTile: startTile, goalTile: goalTile, costLimit: request.costLimit,
                                costTable: .table(for: request.movementMode))
        states[id] = RequesterState(goalTile: goalTile,
                                    waitingSinceTick: states[id]?.waitingSinceTick ?? tick,
                                    search: search, finished: nil, finishedTick: 0)
    }

    /// Spends the node budget on unfinished searches, longest waiting first.
    private mutating func serve(_ ordered: [PathRequest], tick: UInt64,
                                materialAt: (CellPosition) -> Material) {
        let queue = ordered.compactMap { request -> (since: UInt64, id: UInt64)? in
            guard let since = states[request.requesterId]?.waitingSinceTick else { return nil }
            return (since, request.requesterId)
        }.sorted { ($0.since, $0.id) < ($1.since, $1.id) }

        var remaining = maxSearchNodesPerTick
        for entry in queue where remaining > 0 {
            let id = entry.id
            remaining -= states[id]?.search?.expand(budget: remaining, grid: &grid, tick: tick,
                                                    materialAt: materialAt) ?? 0
            if states[id]?.search?.outcome == .searching { continue }
            let finished = states[id]?.search?.result(requesterId: id, grid: grid)
            states[id]?.finished = finished
            states[id]?.finishedTick = tick
            states[id]?.search = nil
            states[id]?.waitingSinceTick = nil
        }
        expandedNodesLastStep = maxSearchNodesPerTick - remaining
    }
}

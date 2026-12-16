/// The path search of one run: one `Pathfinder` over the run's world, stepped
/// once per tick with every path follower's request. Session-only.
struct CreaturePathing: Sendable {
    private(set) var pathfinder: Pathfinder
    private(set) var lastSteppedTick: UInt64?
    /// The run's world cells; every cell outside them reads as wall.
    let region: CellRect

    init(region: CellRect) {
        // The pathfinder covers whole tiles: round the region outward.
        let mask = ~(NavigationGrid.tileEdge - 1)
        let origin = CellPosition(x: region.minX & mask, y: region.minY & mask)
        let endX = (region.maxX + NavigationGrid.tileEdge) & mask
        let endY = (region.maxY + NavigationGrid.tileEdge) & mask
        self.region = region
        pathfinder = Pathfinder(origin: origin, cellWidth: endX - origin.x, cellHeight: endY - origin.y)
    }

    /// Requests a path to `target` for every creature that wants one, runs one
    /// search tick and hands each creature its answer. A tick not after the
    /// last stepped one does nothing.
    mutating func step(tick: UInt64, creatures: inout [Creature], target: CellPosition,
                       materialAt: (CellPosition) -> Material) {
        if let lastSteppedTick, tick <= lastSteppedTick { return }
        lastSteppedTick = tick
        var requests: [PathRequest] = []
        var indexById: [UInt64: Int] = [:]
        for index in creatures.indices {
            if let request = creatures[index].requestPath(to: target, worldTick: tick) {
                requests.append(request)
                indexById[request.requesterId] = index
            }
        }
        // Stepped with no requests too, so it forgets creatures that stopped asking.
        let region = region
        let results = pathfinder.step(tick: tick, requests: requests) { cell in
            region.contains(cell) ? materialAt(cell) : .sanctuaryWall
        }
        for result in results {
            guard let index = indexById[result.requesterId] else {
                preconditionFailure("path result for a creature that did not ask")
            }
            creatures[index].receivePath(result)
        }
    }
}

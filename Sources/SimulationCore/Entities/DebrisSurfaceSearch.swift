/// Breadth-first search for the nearest cell where a waiting debris particle
/// may rest, through the cells it may pass. Orthogonal steps only, so matter
/// never slips through a diagonal gap between two solids.
///
/// One value serves one debris pass for one class of materials (blocking or
/// not). A search that ends without a result seals every cell it visited:
/// later searches of the pass skip those cells. That stays right within the
/// pass, because debris only fills cells.
struct DebrisSurfaceSearch {
    struct Result: Equatable {
        /// The first restable cell discovered; nil when there is none.
        let cell: CellPosition?
        /// Cells the search entered, its start included; 0 when the start was
        /// already sealed.
        let visitedCount: Int
    }

    /// Neighbour order: up, left, right, down (y grows upward).
    private static let steps: [(x: Int, y: Int)] = [(0, 1), (-1, 0), (1, 0), (0, -1)]
    private static let sealedStamp = UInt32.max

    /// Offset of each touched chunk's cells in `stamps`. Only looked up, never
    /// iterated.
    private var stampOffsets: [ChunkPosition: Int] = [:]
    /// Per cell: 0 = never visited, `sealedStamp` = sealed, else the number of
    /// the last search that visited it.
    private var stamps: [UInt32] = []
    private var lastChunk: ChunkPosition?
    private var lastOffset = 0
    /// The cells of the running search in discovery order.
    private var queue: [CellPosition] = []
    private var searchNumber: UInt32 = 0

    /// Searches from `start`, which may itself be impassable: matter leaves its
    /// own cell whatever that cell holds.
    @inline(__always)
    mutating func nearestRestingCell(from start: CellPosition, passable: (CellPosition) -> Bool,
                                     restable: (CellPosition) -> Bool) -> Result {
        let startIndex = stampIndex(of: start)
        guard stamps[startIndex] != Self.sealedStamp else { return Result(cell: nil, visitedCount: 0) }
        guard !restable(start) else { return Result(cell: start, visitedCount: 1) }

        searchNumber += 1
        stamps[startIndex] = searchNumber
        queue.removeAll(keepingCapacity: true)
        queue.append(start)
        var head = 0
        while head < queue.count {
            let cell = queue[head]
            head += 1
            for step in Self.steps {
                let neighbour = CellPosition(x: cell.x + step.x, y: cell.y + step.y)
                let index = stampIndex(of: neighbour)
                guard stamps[index] != searchNumber, stamps[index] != Self.sealedStamp,
                      passable(neighbour) else { continue }
                if restable(neighbour) {
                    return Result(cell: neighbour, visitedCount: queue.count)
                }
                stamps[index] = searchNumber
                queue.append(neighbour)
            }
        }

        for cell in queue {
            stamps[stampIndex(of: cell)] = Self.sealedStamp
        }
        return Result(cell: nil, visitedCount: queue.count)
    }

    @inline(__always)
    private mutating func stampIndex(of cell: CellPosition) -> Int {
        let (chunk, index) = SimulationGrid.locate(cell)
        if chunk != lastChunk {
            lastOffset = stampOffset(of: chunk)
            lastChunk = chunk
        }
        return lastOffset + index
    }

    private mutating func stampOffset(of chunk: ChunkPosition) -> Int {
        if let offset = stampOffsets[chunk] { return offset }
        let offset = stamps.count
        stamps.append(contentsOf: repeatElement(0, count: SimulationGrid.cellCount))
        stampOffsets[chunk] = offset
        return offset
    }
}

/// The waiting searches of one debris pass and the work they have done.
struct DebrisWaitingSearches {
    /// Kept apart because the player's body bars only blocking materials.
    private var blocking = DebrisSurfaceSearch()
    private var nonBlocking = DebrisSurfaceSearch()
    /// Cells visited by the searches that found a resting cell. Searches of
    /// sealed regions do not count, so sealed debris never delays other debris.
    private var successfulVisitCount = 0

    /// The nearest cell where a particle waiting in `start` may rest; nil when
    /// it is sealed in or the pass has used up `debrisSearchCellsPerTick`.
    @inline(__always)
    mutating func nearestRestingCell(from start: CellPosition, blocksCharacter: Bool,
                                     passable: (CellPosition) -> Bool,
                                     restable: (CellPosition) -> Bool) -> CellPosition? {
        guard successfulVisitCount < debrisSearchCellsPerTick else { return nil }
        let result = blocksCharacter
            ? blocking.nearestRestingCell(from: start, passable: passable, restable: restable)
            : nonBlocking.nearestRestingCell(from: start, passable: passable, restable: restable)
        if result.cell != nil { successfulVisitCount += result.visitedCount }
        return result.cell
    }
}

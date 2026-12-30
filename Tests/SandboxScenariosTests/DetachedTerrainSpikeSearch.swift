@testable import SimulationCore

/// Bounds of one tick's search for detached terrain.
struct SpikeSearchLimits: Equatable, Encodable {
    /// The largest piece that can come free; a larger one counts as attached.
    var maximumPieceCells: Int
    /// Cells all searches of one tick may discover together.
    var maximumVisitedCellsPerTick: Int

    static let chosen = SpikeSearchLimits(maximumPieceCells: 1024, maximumVisitedCellsPerTick: 8192)
}

struct SpikePieceCell: Hashable {
    let position: CellPosition
    let material: Material
    let thermal: ThermalCellState

    /// Leaves `thermal` out, which is not `Hashable`; equality still compares it.
    func hash(into hasher: inout Hasher) {
        hasher.combine(position)
        hasher.combine(material)
    }
}

struct SpikeDetachedPiece: Hashable {
    /// Sorted by (y, x).
    let cells: [SpikePieceCell]
}

struct SpikeSearchResult: Equatable {
    /// In the order the searches found them.
    var detached: [SpikeDetachedPiece] = []
    /// Searches that ended attached, `cappedSearches` included.
    var attachedSearches = 0
    /// Searches stopped by discovering one cell more than `maximumPieceCells`.
    var cappedSearches = 0
    /// Cells discovered this tick, those of a search cut off by the budget included.
    var visitedCells = 0
    /// Seeds without a verdict, to run first next tick in this order.
    var leftoverSeeds: [CellPosition] = []
}

/// Where a piece can come free: a chunk outside any of the three holds what
/// touches it.
struct SpikeSearchArea {
    let worldRect: ChunkRegion
    /// The region the last tick advanced; nil when it advanced every chunk.
    let active: ChunkRegion?
    /// The resident chunks; nil when the simulation is not residency-gated.
    let resident: Set<ChunkPosition>?

    func contains(_ chunk: ChunkPosition) -> Bool {
        worldRect.contains(chunk) && active?.contains(chunk) ?? true && resident?.contains(chunk) ?? true
    }
}

/// Finds static terrain that the removal of static cells cut free. Serial, and
/// ordered by (y, x): sets and dictionaries are only looked up, or sorted after
/// a pass over them.
enum SpikeSearch {
    /// Down, left, right, up.
    private static let neighborOffsets = [(0, -1), (-1, 0), (1, 0), (0, 1)]

    static func isStatic(_ material: Material) -> Bool {
        material.properties.phase == .static
    }

    /// Static materials that already settle cell by cell: ice and permafrost.
    static func isSettling(_ material: Material) -> Bool {
        isStatic(material) && MaterialBehavior.forMaterial(material) is MovingBehavior
    }

    /// The cells that were static in `previous` and are not in `current`,
    /// whatever removed them, sorted by (y, x). `current` lists as dirty every
    /// chunk changed since `previous`.
    static func removedStaticCells(previous: SimulationSnapshot,
                                   current: SimulationSnapshot) -> [CellPosition] {
        var removed: [CellPosition] = []
        func collect(_ old: ChunkSnapshot, isStillStatic: (Int, Material) -> Bool) {
            for (index, material) in old.cells.enumerated()
            where isStatic(material) && !isStillStatic(index, material) {
                removed.append(CellPosition(x: old.position.x * SimulationGrid.chunkSize + index % SimulationGrid.chunkSize,
                                            y: old.position.y * SimulationGrid.chunkSize + index / SimulationGrid.chunkSize))
            }
        }
        for chunk in current.chunks.dirty {
            guard let old = previous.chunk(at: chunk.position), !chunk.sharesStorage(with: old) else { continue }
            let cells = chunk.cells
            collect(old) { index, material in cells[index] == material || isStatic(cells[index]) }
        }
        // A chunk that lost its last cell is deallocated and never listed as dirty.
        for position in previous.chunks.fullKeys where !current.chunks.fullKeys.contains(position) {
            guard let old = previous.chunk(at: position) else { continue }
            collect(old) { _, _ in false }
        }
        return removed.sorted(by: precedes)
    }

    /// The static cells beside `removed` that can come free, sorted by (y, x).
    static func seeds(removed: [CellPosition], in snapshot: SimulationSnapshot) -> [CellPosition] {
        var memory = SearchMemory(snapshot: snapshot, area: nil)
        var seeds: Set<CellPosition> = []
        for cell in removed {
            for (dx, dy) in neighborOffsets {
                let neighbor = CellPosition(x: cell.x + dx, y: cell.y + dy)
                if canComeFree(memory.cell(at: neighbor).material) { seeds.insert(neighbor) }
            }
        }
        return seeds.sorted(by: precedes)
    }

    /// Judges the piece around each seed, `leftovers` before `seeds`, in the
    /// given order. With budget left a verdict depends only on the connected
    /// piece: whether it touches an anchor and whether it exceeds the cap.
    static func run(seeds: [CellPosition], leftovers: [CellPosition], snapshot: SimulationSnapshot,
                    area: SpikeSearchArea, limits: SpikeSearchLimits) -> SpikeSearchResult {
        precondition(limits.maximumPieceCells > 0
                        && limits.maximumVisitedCellsPerTick > limits.maximumPieceCells,
                     "The budget must cover one whole search, or a seed could wait forever")
        var result = SpikeSearchResult()
        var memory = SearchMemory(snapshot: snapshot, area: area)
        var isBudgetSpent = false
        var leftoverSet: Set<CellPosition> = []
        for seed in leftovers + seeds {
            let cell = memory.cell(at: seed)
            guard canComeFree(cell.material), cell.mark == .unjudged else { continue }
            if !isBudgetSpent {
                switch search(from: seed, memory: &memory, limits: limits, visitedCells: &result.visitedCells) {
                case .detached(let piece):
                    result.detached.append(piece)
                case .attached(let isCapped):
                    result.attachedSearches += 1
                    if isCapped { result.cappedSearches += 1 }
                case .outOfBudget:
                    isBudgetSpent = true
                }
            }
            if isBudgetSpent, leftoverSet.insert(seed).inserted { result.leftoverSeeds.append(seed) }
        }
        return result
    }

    private enum Verdict {
        case detached(SpikeDetachedPiece)
        case attached(isCapped: Bool)
        case outOfBudget
    }

    /// Flood fill from `seed`, first in, first out.
    private static func search(from seed: CellPosition, memory: inout SearchMemory, limits: SpikeSearchLimits,
                               visitedCells: inout Int) -> Verdict {
        var members: [CellPosition] = []
        /// Adds `position` to the piece; returns the verdict that forces, if any.
        func discover(_ position: CellPosition) -> Verdict? {
            guard visitedCells < limits.maximumVisitedCellsPerTick else { return .outOfBudget }
            visitedCells += 1
            members.append(position)
            memory.mark(position, as: .discovered)
            return members.count > limits.maximumPieceCells ? .attached(isCapped: true) : nil
        }
        /// Follows the piece to its end; returns what stopped it early, if anything.
        func fill() -> Verdict? {
            if let verdict = discover(seed) { return verdict }
            guard memory.cell(at: seed).isInArea else { return .attached(isCapped: false) }
            var next = 0
            while next < members.count {
                let member = members[next]
                next += 1
                for (dx, dy) in neighborOffsets {
                    let position = CellPosition(x: member.x + dx, y: member.y + dy)
                    let cell = memory.cell(at: position)
                    if !cell.isInArea || cell.material.isIndestructible || cell.mark == .attached {
                        return .attached(isCapped: false)
                    }
                    guard cell.mark == .unjudged, isStatic(cell.material) else { continue }
                    if let verdict = discover(position) { return verdict }
                }
            }
            return nil
        }

        guard let verdict = fill() else {
            for member in members { memory.mark(member, as: .detached) }
            let cells = members.sorted(by: precedes).map { memory.pieceCell(at: $0) }
            return .detached(SpikeDetachedPiece(cells: cells))
        }
        // A search without a verdict leaves its cells to the next tick.
        let mark: SearchMemory.Mark = if case .outOfBudget = verdict { .unjudged } else { .attached }
        for member in members { memory.mark(member, as: mark) }
        return verdict
    }

    private static func canComeFree(_ material: Material) -> Bool {
        isStatic(material) && !material.isIndestructible
    }

    private static func precedes(_ lhs: CellPosition, _ rhs: CellPosition) -> Bool {
        (lhs.y, lhs.x) < (rhs.y, rhs.x)
    }
}

/// The snapshot's cells with this tick's search marks beside them, one page per
/// chunk looked up.
private struct SearchMemory {
    enum Mark: UInt8 {
        case unjudged, discovered, attached, detached
    }

    struct Cell {
        let material: Material
        let mark: Mark
        let isInArea: Bool
    }

    private struct Page {
        let position: ChunkPosition
        let isInArea: Bool
        /// nil for an absent chunk, which is empty space.
        let chunk: ChunkSnapshot?
        let cells: [Material]
        /// Empty until the first mark.
        var marks: [Mark] = []
    }

    private let snapshot: SimulationSnapshot
    /// nil when every chunk counts as inside.
    private let area: SpikeSearchArea?
    private var pages: [Page] = []
    private var pageIndices: [ChunkPosition: Int] = [:]
    private var lastPage = -1

    init(snapshot: SimulationSnapshot, area: SpikeSearchArea?) {
        self.snapshot = snapshot
        self.area = area
    }

    mutating func cell(at position: CellPosition) -> Cell {
        let (chunk, index) = SimulationGrid.locate(position)
        let page = pageIndex(of: chunk)
        return Cell(material: pages[page].cells.isEmpty ? .empty : pages[page].cells[index],
                    mark: pages[page].marks.isEmpty ? .unjudged : pages[page].marks[index],
                    isInArea: pages[page].isInArea)
    }

    mutating func mark(_ position: CellPosition, as mark: Mark) {
        let (chunk, index) = SimulationGrid.locate(position)
        let page = pageIndex(of: chunk)
        if pages[page].marks.isEmpty {
            pages[page].marks = Array(repeating: .unjudged, count: SimulationGrid.cellCount)
        }
        pages[page].marks[index] = mark
    }

    func pieceCell(at position: CellPosition) -> SpikePieceCell {
        let (chunkPosition, index) = SimulationGrid.locate(position)
        guard let chunk = snapshot.chunk(at: chunkPosition) else {
            preconditionFailure("A piece cell lies in an absent chunk")
        }
        return SpikePieceCell(position: position, material: chunk.cells[index],
                              thermal: chunk.thermalStates[index])
    }

    private mutating func pageIndex(of position: ChunkPosition) -> Int {
        if lastPage >= 0, pages[lastPage].position == position { return lastPage }
        if let known = pageIndices[position] {
            lastPage = known
            return known
        }
        let chunk = snapshot.chunk(at: position)
        pages.append(Page(position: position, isInArea: area?.contains(position) ?? true,
                          chunk: chunk, cells: chunk?.cells ?? []))
        lastPage = pages.count - 1
        pageIndices[position] = lastPage
        return lastPage
    }
}

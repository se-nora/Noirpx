/// What waiting debris meets in one chunk, one word per cell row: bit x of
/// element y is the chunk's local cell (x, y).
struct DebrisChunkRows {
    /// Cells debris may enter that hold nothing.
    var empty: [UInt64]
    /// Cells debris may enter that hold liquid, powder, gas or fire.
    var filled: [UInt64]
    /// The player's body cells, whatever they hold.
    var body: [UInt64]

    /// A chunk debris may not enter.
    static let closed = DebrisChunkRows(empty: noCells, filled: noCells, body: noCells)
    static let noCells = [UInt64](repeating: 0, count: SimulationGrid.chunkSize)

    static let emptyClass: UInt8 = 1
    static let filledClass: UInt8 = 2
    /// `emptyClass`, `filledClass` or 0 (static, a wall) per material raw value.
    static let classByRawValue: [UInt8] = {
        var table = [UInt8](repeating: 0, count: 256)
        for material in Material.allCases {
            switch material.properties.phase {
            case .empty: table[Int(material.rawValue)] = emptyClass
            case .static: break
            case .powder, .liquid, .gas, .energy: table[Int(material.rawValue)] = filledClass
            }
        }
        return table
    }()
}

/// Finds the cell where a waiting debris particle comes to rest.
///
/// The particle's region is every filled cell connected to it through cell
/// edges, so matter never slips through a diagonal gap between two solids. The
/// result is the empty cell beside the region that is nearest to the particle
/// by |dx| + |dy|; of equally near ones the highest, then the leftmost. The
/// player's body bars only materials that block the character: for those its
/// empty cells belong to the region instead.
///
/// The region is filled a row piece at a time: the cells of one chunk row that
/// are entered in one step. One value serves one debris pass. It reads each
/// chunk once, so the pass reports every deposit to it.
struct DebrisSurfaceSearch {
    struct Result: Equatable {
        /// The cell to rest in; nil when the particle is sealed in or the pass
        /// has used up `debrisSearchRowsPerTick`.
        let cell: CellPosition?
        /// Row pieces entered; 0 when no search was needed.
        let visitedCount: Int
    }

    /// One cell row of a loaded chunk.
    private struct Row {
        var empty: UInt64
        var filled: UInt64
        let body: UInt64
        /// Cells of the running search's region.
        var visited: UInt64 = 0
        /// Cells of regions found to have no way out, per material class. That
        /// stays right within the pass, because debris only fills empty cells
        /// and a sealed region touches none.
        var sealedForBlocking: UInt64 = 0
        var sealedForNonBlocking: UInt64 = 0

        func restable(blocksCharacter: Bool) -> UInt64 {
            blocksCharacter ? empty & ~body : empty
        }

        /// Cells a search may enter besides its start.
        func enterable(blocksCharacter: Bool) -> UInt64 {
            blocksCharacter ? filled | (empty & body) : filled
        }

        func sealed(blocksCharacter: Bool) -> UInt64 {
            blocksCharacter ? sealedForBlocking : sealedForNonBlocking
        }
    }

    private struct RowPiece {
        let row: Int
        let bits: UInt64
    }

    private enum Side: Int, CaseIterable {
        case above, left, right, below

        func neighbour(of chunk: ChunkPosition) -> ChunkPosition {
            switch self {
            case .above: ChunkPosition(x: chunk.x, y: chunk.y + 1)
            case .left: ChunkPosition(x: chunk.x - 1, y: chunk.y)
            case .right: ChunkPosition(x: chunk.x + 1, y: chunk.y)
            case .below: ChunkPosition(x: chunk.x, y: chunk.y - 1)
            }
        }
    }

    private static let rowsPerChunk = SimulationGrid.chunkSize
    private static let lastBit = UInt64(1) << 63

    /// Slot of each loaded chunk. Only looked up, never iterated.
    private var slots: [ChunkPosition: Int] = [:]
    /// The chunk in each slot.
    private var chunks: [ChunkPosition] = []
    /// `rowsPerChunk` rows per slot.
    private var rows: [Row] = []
    /// The neighbour's slot per slot and `Side`; nil until first needed.
    private var neighbourSlots: [Int?] = []
    /// The region of the running search in discovery order.
    private var queue: [RowPiece] = []
    /// Row pieces of the searches that found a resting cell. Searches of sealed
    /// regions do not count, so sealed debris never delays other debris.
    private var successfulRowCount = 0

    /// Searches from `start`, which belongs to the region whatever it holds:
    /// matter leaves its own cell even when that has turned solid.
    mutating func nearestRestingCell(from start: CellPosition, blocksCharacter: Bool,
                                     rows chunkRows: (ChunkPosition) -> DebrisChunkRows) -> Result {
        guard successfulRowCount < debrisSearchRowsPerTick else { return Result(cell: nil, visitedCount: 0) }
        let (chunk, index) = SimulationGrid.locate(start)
        let startRow = slot(of: chunk, chunkRows) * Self.rowsPerChunk + index / SimulationGrid.chunkSize
        let startBit = UInt64(1) << UInt64(index % SimulationGrid.chunkSize)
        guard rows[startRow].sealed(blocksCharacter: blocksCharacter) & startBit == 0 else {
            return Result(cell: nil, visitedCount: 0)
        }
        guard rows[startRow].restable(blocksCharacter: blocksCharacter) & startBit == 0 else {
            successfulRowCount += 1
            return Result(cell: start, visitedCount: 1)
        }

        queue.removeAll(keepingCapacity: true)
        enter(startRow, from: startBit, start: startBit, blocksCharacter: blocksCharacter)
        var nearest: Outlet?
        var head = 0
        while head < queue.count {
            let piece = queue[head]
            head += 1
            let slot = piece.row / Self.rowsPerChunk
            let localY = piece.row % Self.rowsPerChunk
            // A piece holds whole runs, so nothing beside it in its row is left to enter.
            noteOutlets(piece.row, from: (piece.bits << 1) | (piece.bits >> 1), start: start,
                        blocksCharacter: blocksCharacter, nearest: &nearest)

            let above = localY < Self.rowsPerChunk - 1
                ? piece.row + 1 : neighbour(.above, of: slot, chunkRows) * Self.rowsPerChunk
            reach(above, from: piece.bits, start: start, blocksCharacter: blocksCharacter, nearest: &nearest)
            let below = localY > 0
                ? piece.row - 1 : (neighbour(.below, of: slot, chunkRows) + 1) * Self.rowsPerChunk - 1
            reach(below, from: piece.bits, start: start, blocksCharacter: blocksCharacter, nearest: &nearest)
            if piece.bits & 1 != 0 {
                reach(neighbour(.left, of: slot, chunkRows) * Self.rowsPerChunk + localY, from: Self.lastBit,
                      start: start, blocksCharacter: blocksCharacter, nearest: &nearest)
            }
            if piece.bits & Self.lastBit != 0 {
                reach(neighbour(.right, of: slot, chunkRows) * Self.rowsPerChunk + localY, from: 1,
                      start: start, blocksCharacter: blocksCharacter, nearest: &nearest)
            }
        }

        if nearest == nil {
            sealRegion(blocksCharacter: blocksCharacter)
        } else {
            successfulRowCount += queue.count
        }
        for piece in queue { rows[piece.row].visited = 0 }
        return Result(cell: nearest?.cell, visitedCount: queue.count)
    }

    /// Keeps the loaded rows equal to the world after debris left `material`
    /// in `cell`.
    mutating func recordDeposit(of material: Material, at cell: CellPosition) {
        let (chunk, index) = SimulationGrid.locate(cell)
        guard let slot = slots[chunk] else { return }
        let row = slot * Self.rowsPerChunk + index / SimulationGrid.chunkSize
        let bit = UInt64(1) << UInt64(index % SimulationGrid.chunkSize)
        rows[row].empty &= ~bit
        if DebrisChunkRows.classByRawValue[Int(material.rawValue)] == DebrisChunkRows.filledClass {
            rows[row].filled |= bit
        }
    }

    // MARK: - Region

    /// Takes the outlets among the `seeds` cells of `row` and enters the rest.
    @inline(__always)
    private mutating func reach(_ row: Int, from seeds: UInt64, start: CellPosition, blocksCharacter: Bool,
                                nearest: inout Outlet?) {
        noteOutlets(row, from: seeds, start: start, blocksCharacter: blocksCharacter, nearest: &nearest)
        enter(row, from: seeds, start: 0, blocksCharacter: blocksCharacter)
    }

    /// Adds to the region every run of enterable cells of `row` that holds a
    /// seed. `start` is the bit of the search's start in its own row.
    @inline(__always)
    private mutating func enter(_ row: Int, from seeds: UInt64, start: UInt64, blocksCharacter: Bool) {
        let cells = rows[row]
        let allowed = (cells.enterable(blocksCharacter: blocksCharacter) | start)
            & ~cells.visited & ~cells.sealed(blocksCharacter: blocksCharacter)
        guard seeds & allowed != 0 else { return }
        let bits = Self.runs(of: allowed, holding: seeds & allowed)
        rows[row].visited |= bits
        queue.append(RowPiece(row: row, bits: bits))
    }

    /// The runs of adjacent bits of `allowed` that hold a bit of `seeds`.
    @inline(__always)
    private static func runs(of allowed: UInt64, holding seeds: UInt64) -> UInt64 {
        guard allowed != .max else { return .max }
        var left = seeds, leftOpen = allowed
        var right = seeds, rightOpen = allowed
        var distance: UInt64 = 1
        while distance < 64 {
            left |= leftOpen & (left << distance)
            leftOpen &= leftOpen << distance
            right |= rightOpen & (right >> distance)
            rightOpen &= rightOpen >> distance
            distance *= 2
        }
        return left | right
    }

    /// Marks the region of a search without an outlet, so later searches skip
    /// it. It has no way out for the other material class either, unless it
    /// holds an empty body cell, where only non-blocking materials may rest. A
    /// start that is not itself filled may join regions the other class still
    /// has to search.
    private mutating func sealRegion(blocksCharacter: Bool) {
        let holdsEmptyCell = queue.contains { rows[$0.row].empty & $0.bits != 0 }
        for piece in queue {
            let shared = holdsEmptyCell ? 0 : piece.bits & rows[piece.row].filled
            rows[piece.row].sealedForBlocking |= blocksCharacter ? piece.bits : shared
            rows[piece.row].sealedForNonBlocking |= blocksCharacter ? shared : piece.bits
        }
    }

    // MARK: - Outlets

    private struct Outlet {
        let cell: CellPosition
        let distance: Int

        func isNearer(than other: Outlet) -> Bool {
            if distance != other.distance { return distance < other.distance }
            if cell.y != other.cell.y { return cell.y > other.cell.y }
            return cell.x < other.cell.x
        }
    }

    /// Compares the nearest outlet among the `seeds` cells of `row` with `nearest`.
    @inline(__always)
    private func noteOutlets(_ row: Int, from seeds: UInt64, start: CellPosition, blocksCharacter: Bool,
                             nearest: inout Outlet?) {
        let outlets = seeds & rows[row].restable(blocksCharacter: blocksCharacter)
        guard outlets != 0 else { return }
        let chunk = chunks[row / Self.rowsPerChunk]
        let originX = chunk.x * SimulationGrid.chunkSize
        let y = chunk.y * SimulationGrid.chunkSize + row % Self.rowsPerChunk
        let x = originX + Self.bit(of: outlets, nearestTo: start.x - originX)
        let outlet = Outlet(cell: CellPosition(x: x, y: y), distance: abs(x - start.x) + abs(y - start.y))
        if nearest.map(outlet.isNearer(than:)) ?? true { nearest = outlet }
    }

    /// The set bit of `bits`, which is not 0, nearest to `column`; the lower of two.
    private static func bit(of bits: UInt64, nearestTo column: Int) -> Int {
        let first = bits.trailingZeroBitCount
        let last = 63 - bits.leadingZeroBitCount
        guard column > first else { return first }
        guard column < last else { return last }
        // Set bits lie on both sides of `column`, or at it.
        let upToColumn = UInt64.max >> UInt64(63 - column)
        let lower = 63 - (bits & upToColumn).leadingZeroBitCount
        let upper = (bits & ~upToColumn).trailingZeroBitCount
        return column - lower <= upper - column ? lower : upper
    }

    // MARK: - Chunks

    private mutating func neighbour(_ side: Side, of slot: Int,
                                    _ chunkRows: (ChunkPosition) -> DebrisChunkRows) -> Int {
        let index = slot * Side.allCases.count + side.rawValue
        if let known = neighbourSlots[index] { return known }
        let found = self.slot(of: side.neighbour(of: chunks[slot]), chunkRows)
        neighbourSlots[index] = found
        return found
    }

    /// The slot of `chunk`, loaded on first use.
    private mutating func slot(of chunk: ChunkPosition, _ chunkRows: (ChunkPosition) -> DebrisChunkRows) -> Int {
        if let slot = slots[chunk] { return slot }
        let slot = chunks.count
        let loaded = chunkRows(chunk)
        slots[chunk] = slot
        chunks.append(chunk)
        for y in 0..<Self.rowsPerChunk {
            rows.append(Row(empty: loaded.empty[y], filled: loaded.filled[y], body: loaded.body[y]))
        }
        neighbourSlots.append(contentsOf: repeatElement(nil, count: Side.allCases.count))
        return slot
    }
}

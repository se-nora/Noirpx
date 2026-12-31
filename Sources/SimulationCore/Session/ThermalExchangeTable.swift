import Dispatch
import Synchronization

/// Reused buffers of the heat exchange pass, and the two steps that need no
/// access to `Simulation`: the owner's scan, which decides what each tile may do
/// this turn, and the parallel run of the units.
final class ThermalExchangeTable {
    /// A chunk the pass looks at. The addresses are for reading and valid until
    /// `makeWritable`.
    struct Entry {
        let position: ChunkPosition
        /// nil for a missing or inactive chunk.
        let chunk: Simulation.SimulationChunk?
        let cells: UnsafePointer<Material>?
        let thermalStates: UnsafePointer<ThermalCellState>?
        var writable: (cells: UnsafeMutablePointer<Material>, thermalStates: UnsafeMutablePointer<ThermalCellState>)?
    }

    /// A tile, by its column and row in the world.
    struct Tile {
        let x: Int
        let y: Int

        @inline(__always)
        var chunk: ChunkPosition {
            ChunkPosition(x: x >> PhasedChunkTable.tilesPerChunkSide.trailingZeroBitCount,
                          y: y >> PhasedChunkTable.tilesPerChunkSide.trailingZeroBitCount)
        }
        @inline(__always)
        var column: Int { x & (PhasedChunkTable.tilesPerChunkSide - 1) }
        @inline(__always)
        var row: Int { y & (PhasedChunkTable.tilesPerChunkSide - 1) }
        /// Index of its first cell in its chunk's arrays.
        @inline(__always)
        var origin: Int { (row * SimulationGrid.chunkSize + column) * PhasedChunkTable.tileSize }
    }

    /// A tile with something to exchange.
    struct Work {
        let tile: Tile
        let entry: Int
        /// Entries of the tiles to the right and above; nil when the unit must
        /// not write there this turn.
        let rightEntry: Int?
        let upperEntry: Int?
        let ownRows: UInt32
        let rightRows: UInt32
        let upperRows: UInt32
    }

    /// Tiles of this tick's colour that own a pair with a warm row, unsorted and
    /// with repeats until `scan`.
    var candidates: [Tile] = []
    private(set) var entries: [Entry] = []
    private var entryIndex: [ChunkPosition: Int] = [:]
    private(set) var work: [Work] = []
    private var units: [ThermalExchangeUnit] = []
    private let cursor = PhasedWorker.UnitCursor()

    /// Per work item: a window, a result and room for its phase changes.
    private var capacity = 0
    private var windows = UnsafeMutablePointer<UInt8>.allocate(capacity: 0)
    private(set) var results = UnsafeMutablePointer<ThermalExchangeUnit.Result>.allocate(capacity: 0)
    private var materialChanges = UnsafeMutablePointer<ThermalExchangeUnit.MaterialChange>.allocate(capacity: 0)

    deinit {
        windows.deallocate()
        results.deallocate()
        materialChanges.deallocate()
    }

    /// The phase changes of work item `index`, in the order they happened.
    func materialChanges(ofWork index: Int) -> UnsafeBufferPointer<ThermalExchangeUnit.MaterialChange> {
        UnsafeBufferPointer(start: materialChanges + index * ThermalExchangeRules.phaseChangesPerTile,
                            count: results[index].materialChangeCount)
    }

    /// Drops every chunk reference and address, keeping the capacity.
    func clear() {
        candidates.removeAll(keepingCapacity: true)
        entries.removeAll(keepingCapacity: true)
        entryIndex.removeAll(keepingCapacity: true)
        work.removeAll(keepingCapacity: true)
        units.removeAll(keepingCapacity: true)
    }

    /// Fills `work` from `candidates` in (tileY, tileX) order. Everything is
    /// read from the cells as they are before the turn: a row bit only says where
    /// to look. A row found at rest loses its bit. Returns the tiles examined.
    ///
    /// `chunk` returns the live chunk at a position, nil when it is missing or inactive.
    func scan(exchangesWithAmbient: Bool, rows: UnsafePointer<ThermalProperties>,
              chunk: (ChunkPosition) -> Simulation.SimulationChunk?) -> Int {
        sortCandidates()
        var scanned = 0
        var previous: Tile?
        for tile in candidates {
            if let previous, previous.x == tile.x, previous.y == tile.y { continue }
            previous = tile
            let ownEntry = entry(at: tile.chunk, chunk)
            guard let ownChunk = entries[ownEntry].chunk else { continue }
            scanned += 1
            reserve(work.count + 1)
            let window = ThermalExchangeWindow(materials: windows + work.count * ThermalExchangeWindow.cellCount)
            fill(window, around: tile, chunk)

            let ownThermal = entries[ownEntry].thermalStates.unsafelyUnwrapped + tile.origin
            let ownRows = rowsNotAtRest(ownChunk.warmTileRows[tile.column, tile.row], of: ownThermal, window,
                                        ambient: ownChunk.tileAmbients[tile.column, tile.row])
            ownChunk.warmTileRows[tile.column, tile.row] = ownRows
            if let item = workItem(tile, ownEntry: ownEntry, ownRows: ownRows, ownThermal: ownThermal,
                                   window: window, exchangesWithAmbient: exchangesWithAmbient, rows: rows,
                                   chunk: chunk) {
                work.append(item)
            }
        }
        return scanned
    }

    /// Heapsort by (tileY, tileX). The standard sort allocates a merge buffer
    /// from 64 elements on, and this runs in every tick.
    private func sortCandidates() {
        candidates.withUnsafeMutableBufferPointer { tiles in
            func precedes(_ a: Tile, _ b: Tile) -> Bool { a.y != b.y ? a.y < b.y : a.x < b.x }
            func siftDown(from start: Int, count: Int) {
                var root = start
                while true {
                    var child = 2 * root + 1
                    guard child < count else { return }
                    if child + 1 < count, precedes(tiles[child], tiles[child + 1]) { child += 1 }
                    guard precedes(tiles[root], tiles[child]) else { return }
                    tiles.swapAt(root, child)
                    root = child
                }
            }
            for start in stride(from: tiles.count / 2 - 1, through: 0, by: -1) {
                siftDown(from: start, count: tiles.count)
            }
            for end in stride(from: tiles.count - 1, to: 0, by: -1) {
                tiles.swapAt(0, end)
                siftDown(from: 0, count: end)
            }
        }
    }

    /// Runs the work on up to `workerCount` threads. The owner has made every
    /// chunk the units write writable. No state is kept per worker, so the
    /// results are the same for every count.
    func run(turn: UInt64, workerCount: Int, exchangesWithAmbient: Bool, rows: UnsafePointer<ThermalProperties>) {
        for (index, item) in work.enumerated() {
            let rightTile = Tile(x: item.tile.x + 1, y: item.tile.y)
            let upperTile = Tile(x: item.tile.x, y: item.tile.y + 1)
            units.append(ThermalExchangeUnit(
                window: ThermalExchangeWindow(materials: windows + index * ThermalExchangeWindow.cellCount),
                own: tileCells(item.tile, entry: item.entry),
                right: item.rightEntry.map { tileCells(rightTile, entry: $0) },
                upper: item.upperEntry.map { tileCells(upperTile, entry: $0) },
                ownRows: item.ownRows, rightRows: item.rightRows, upperRows: item.upperRows,
                materialChanges: materialChanges + index * ThermalExchangeRules.phaseChangesPerTile,
                result: results + index))
        }
        units.withUnsafeBufferPointer { units in
            let job = Job(units: units, turn: turn, exchangesWithAmbient: exchangesWithAmbient, rows: rows,
                          cursor: cursor)
            cursor.next.store(0, ordering: .relaxed)
            let iterations = min(workerCount, units.count)
            if iterations <= 1 {
                job.run()
            } else {
                DispatchQueue.concurrentPerform(iterations: iterations) { _ in job.run() }
            }
        }
    }

    /// Gives the chunk of `entry` buffers of its own to write to, and stamps it with the tick.
    func makeWritable(entry: Int, tick: UInt64) {
        guard entries[entry].writable == nil, let chunk = entries[entry].chunk else { return }
        chunk.heatExchangeWritableTick = tick
        entries[entry].writable = (chunk.cells.uniqueBaseAddress(), chunk.thermalStates.uniqueBaseAddress())
    }

    /// The units of one tick: each thread claims the next one until none is left.
    /// Units touch no common cell, and each writes its own result.
    private struct Job: @unchecked Sendable {
        let units: UnsafeBufferPointer<ThermalExchangeUnit>
        let turn: UInt64
        let exchangesWithAmbient: Bool
        let rows: UnsafePointer<ThermalProperties>
        let cursor: PhasedWorker.UnitCursor

        func run() {
            while true {
                let index = cursor.next.wrappingAdd(1, ordering: .relaxed).oldValue
                guard index < units.count else { return }
                units[index].run(turn: turn, exchangesWithAmbient: exchangesWithAmbient, rows: rows)
            }
        }
    }

    private func tileCells(_ tile: Tile, entry: Int) -> ThermalExchangeUnit.TileCells {
        guard let writable = entries[entry].writable, let chunk = entries[entry].chunk else {
            preconditionFailure("a unit writes a chunk the owner has not made writable")
        }
        return ThermalExchangeUnit.TileCells(cells: writable.cells + tile.origin,
                                             thermalStates: writable.thermalStates + tile.origin,
                                             ambient: chunk.tileAmbients[tile.column, tile.row])
    }

    private func entry(at position: ChunkPosition, _ chunk: (ChunkPosition) -> Simulation.SimulationChunk?) -> Int {
        if let index = entryIndex[position] { return index }
        let chunk = chunk(position)
        entries.append(Entry(position: position, chunk: chunk, cells: chunk?.cells.sharedReadBaseAddress(),
                             thermalStates: chunk?.thermalStates.sharedReadBaseAddress(), writable: nil))
        entryIndex[position] = entries.count - 1
        return entries.count - 1
    }

    /// Grows the per-item buffers. Windows filled by this scan move along;
    /// results and changes are not in use yet.
    private func reserve(_ count: Int) {
        guard count > capacity else { return }
        let newCapacity = max(count, capacity * 2, 16)
        let newWindows = UnsafeMutablePointer<UInt8>.allocate(capacity: newCapacity * ThermalExchangeWindow.cellCount)
        newWindows.update(from: windows, count: work.count * ThermalExchangeWindow.cellCount)
        windows.deallocate()
        windows = newWindows
        results.deallocate()
        results = .allocate(capacity: newCapacity)
        materialChanges.deallocate()
        materialChanges = .allocate(capacity: newCapacity * ThermalExchangeRules.phaseChangesPerTile)
        capacity = newCapacity
    }

    /// Reads the tile and its rim out of up to nine chunks.
    private func fill(_ window: ThermalExchangeWindow, around tile: Tile,
                      _ chunk: (ChunkPosition) -> Simulation.SimulationChunk?) {
        let width = SimulationGrid.chunkSize
        let last = PhasedChunkTable.tileSize + 1
        let minX = tile.x * PhasedChunkTable.tileSize
        let minY = tile.y * PhasedChunkTable.tileSize
        var y = -1
        while y <= last {
            let (_, firstIndex) = SimulationGrid.locate(CellPosition(x: minX, y: minY + y))
            let rowsHere = min(last - y + 1, width - firstIndex / width)
            var x = -1
            while x <= last {
                let (position, index) = SimulationGrid.locate(CellPosition(x: minX + x, y: minY + y))
                let columnsHere = min(last - x + 1, width - index % width)
                let cells = entries[entry(at: position, chunk)].cells
                for row in 0..<rowsHere {
                    let target = window.materials + ThermalExchangeWindow.index(x: x, y: y + row)
                    if let cells {
                        let source = cells + index + row * width
                        for column in 0..<columnsHere { target[column] = source[column].rawValue }
                    } else {
                        target.update(repeating: ThermalExchangeWindow.missing, count: columnsHere)
                    }
                }
                x += columnsHere
            }
            y += rowsHere
        }
    }

    /// The rows of `candidates` with an occupied cell off the tile's ambient
    /// temperature or with latent heat. Reads each row up to its first such cell.
    private func rowsNotAtRest(_ candidates: UInt32, of thermalStates: UnsafePointer<ThermalCellState>,
                               _ window: ThermalExchangeWindow, ambient: Int16) -> UInt32 {
        var remaining = candidates
        var warm: UInt32 = 0
        while remaining != 0 {
            let row = remaining.trailingZeroBitCount
            remaining &= remaining &- 1
            let states = thermalStates + row * SimulationGrid.chunkSize
            let materials = window.materials + ThermalExchangeWindow.index(x: 0, y: row)
            for column in 0..<PhasedChunkTable.tileSize
            where !states[column].isAtRest(ambient: ambient) && materials[column] != Material.empty.rawValue {
                warm |= UInt32(1) << UInt32(row)
                break
            }
        }
        return warm
    }

    /// The tile's work for this turn, or nil when nothing in it can exchange.
    ///
    /// A neighbouring chunk is entered only through an edge that has an
    /// exchangeable pair now. Each edge is checked on its own, up to its first
    /// such pair; an edge without one stays closed for the whole turn even if a
    /// pair on it becomes exchangeable meanwhile.
    private func workItem(_ tile: Tile, ownEntry: Int, ownRows: UInt32, ownThermal: UnsafePointer<ThermalCellState>,
                          window: ThermalExchangeWindow, exchangesWithAmbient: Bool,
                          rows: UnsafePointer<ThermalProperties>,
                          chunk: (ChunkPosition) -> Simulation.SimulationChunk?) -> Work? {
        let width = SimulationGrid.chunkSize
        let last = PhasedChunkTable.tileSize - 1
        let rightTile = Tile(x: tile.x + 1, y: tile.y)
        let upperTile = Tile(x: tile.x, y: tile.y + 1)
        let rightEntry = entry(at: rightTile.chunk, chunk)
        let upperEntry = entry(at: upperTile.chunk, chunk)
        let rightThermal = entries[rightEntry].thermalStates.map { $0 + rightTile.origin }
        let upperThermal = entries[upperEntry].thermalStates.map { $0 + upperTile.origin }
        let rightRows = entries[rightEntry].chunk?.warmTileRows[rightTile.column, rightTile.row] ?? 0
        let upperRows = entries[upperEntry].chunk?.warmTileRows[upperTile.column, upperTile.row] ?? 0
        // A missing neighbour's value is never read: nothing exchanges with it.
        let ambient = entries[ownEntry].chunk?.tileAmbients[tile.column, tile.row] ?? 0
        let rightAmbient = entries[rightEntry].chunk?.tileAmbients[rightTile.column, rightTile.row] ?? ambient
        let upperAmbient = entries[upperEntry].chunk?.tileAmbients[upperTile.column, upperTile.row] ?? ambient

        /// Whether heat would move between the own cell and the neighbour cell,
        /// whose tile has `neighbourAmbient`.
        func isExchangeable(_ index: Int, _ state: ThermalCellState, _ neighbourIndex: Int,
                            _ neighbour: ThermalCellState, neighbourAmbient: Int16) -> Bool {
            let empty = Material.empty.rawValue
            let material = window.materials[index]
            let neighbourMaterial = window.materials[neighbourIndex]
            guard material != empty, neighbourMaterial != empty else { return false }
            return ThermalExchangeRules.pairTransfer(
                state, rows[Int(material)], ambient: ambient,
                neighbour, rows[Int(neighbourMaterial)], ambient: neighbourAmbient) != 0
        }

        var opensRight = false
        if let rightThermal {
            for row in 0...last where (ownRows | rightRows) & (UInt32(1) << UInt32(row)) != 0 {
                if isExchangeable(ThermalExchangeWindow.index(x: last, y: row), ownThermal[row * width + last],
                                  ThermalExchangeWindow.index(x: last + 1, y: row), rightThermal[row * width],
                                  neighbourAmbient: rightAmbient) {
                    opensRight = true
                    break
                }
            }
        }
        var opensUpper = false
        if let upperThermal, (ownRows >> UInt32(last) | upperRows) & 1 != 0 {
            for column in 0...last
            where isExchangeable(ThermalExchangeWindow.index(x: column, y: last), ownThermal[last * width + column],
                                 ThermalExchangeWindow.index(x: column, y: last + 1), upperThermal[column],
                                 neighbourAmbient: upperAmbient) {
                opensUpper = true
                break
            }
        }

        /// Whether the row holds a cell that exchanges within the tile, with its
        /// surroundings, or starts to freeze.
        func hasInteriorWork(row: Int) -> Bool {
            for column in 0...last {
                let index = ThermalExchangeWindow.index(x: column, y: row)
                let material = window.materials[index]
                guard material != Material.empty.rawValue else { continue }
                let properties = rows[Int(material)]
                let offset = row * width + column
                let state = ownThermal[offset]
                if column < last, isExchangeable(index, state, index + 1, ownThermal[offset + 1],
                                                    neighbourAmbient: ambient) { return true }
                if row < last, isExchangeable(index, state, index + ThermalExchangeWindow.side,
                                              ownThermal[offset + width], neighbourAmbient: ambient) { return true }
                if window.startsNucleation(at: index, state, properties) { return true }
                if exchangesWithAmbient, ThermalExchangeRules.ambientTransfer(
                    state, properties, ambient: ambient, openFaces: window.openFaces(at: index),
                    emptyConductivity: rows[Int(Material.empty.rawValue)].conductivity) != 0 { return true }
            }
            return false
        }

        var hasWork = opensRight || opensUpper
        for row in 0...last where !hasWork && ThermalExchangeUnit.visits(row: row, ownRows: ownRows, rightRows: 0,
                                                                        upperRows: 0) {
            hasWork = hasInteriorWork(row: row)
        }
        guard hasWork else { return nil }
        // The tile's own chunk is written anyway, so a neighbour tile in it is always open.
        let entersRight = opensRight || (rightEntry == ownEntry)
        let entersUpper = opensUpper || (upperEntry == ownEntry)
        return Work(tile: tile, entry: ownEntry, rightEntry: entersRight ? rightEntry : nil,
                    upperEntry: entersUpper ? upperEntry : nil,
                    ownRows: ownRows, rightRows: entersRight ? rightRows : 0, upperRows: entersUpper ? upperRows : 0)
    }
}

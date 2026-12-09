/// The per-tick chunk table of the phased material pass.
///
/// The simulation owner builds the table serially before each phase: one
/// entry per chunk that the phase's units can reach, holding stable base
/// addresses of the chunk's cell, thermal and motion arrays. Workers read and
/// write cells only through these addresses and never touch `Simulation`,
/// Swift arrays or reference counts. Between phases the owner adds entries,
/// merges the workers' accumulators and refreshes the frozen acting rows; it
/// never replaces an entry, so every address stays valid until `clear()`.
///
/// Entry kinds:
/// - writable: an existing chunk inside the active region; its arrays are made
///   unique serially (`COWArray.uniqueBaseAddress()`) and its moved stamps are
///   preallocated, so workers write disjoint elements in place.
/// - provisional: a missing chunk inside the active region and the coordinate
///   bounds. It comes from a recycle pool and joins the simulation's storage
///   only when the tick commits with occupied cells; until then it is a
///   writable scratch chunk that the snapshot, dirty and removed sets never see.
/// - read-only: an existing chunk outside the active region. Its arrays are
///   read through `COWArray.sharedReadBaseAddress()` without a copy; writing to
///   one traps.
///
/// While the table is live nothing calls `COWArray.write(_:)`, replaces a
/// chunk's moved stamps or otherwise mutates the arrays behind its addresses.
final class PhasedChunkTable {
    /// Edge of a scheduling tile in cells. Divides the chunk size.
    static let tileSize = 32
    /// Largest Chebyshev distance, in cells, between a cell the phased pass
    /// processes and any cell it reads or writes during that cell's turn.
    static let maximumReach = 4
    /// Tiles along one chunk edge.
    static let tilesPerChunkSide = SimulationGrid.chunkSize / tileSize
    /// Number of checkerboard phases.
    static let phaseCount = 4
    /// Recycled provisional chunks kept for later ticks. Allocation of a needed
    /// provisional entry never fails; this only bounds retained memory.
    static let maximumRecycledChunks = 64

    enum Access {
        case writable
        case provisional
        case readOnly
    }

    /// Stable addresses of one chunk's arrays. The writable addresses are nil
    /// for read-only entries.
    struct Entry {
        let position: ChunkPosition
        let access: Access
        let cells: UnsafePointer<Material>
        let thermalStates: UnsafePointer<ThermalCellState>
        let velocityYQ8: UnsafePointer<Int32>
        let travelRemainderQ8: UnsafePointer<Int32>
        let writableCells: UnsafeMutablePointer<Material>?
        let writableThermalStates: UnsafeMutablePointer<ThermalCellState>?
        let writableVelocityYQ8: UnsafeMutablePointer<Int32>?
        let writableTravelRemainderQ8: UnsafeMutablePointer<Int32>?
        let movedStamp: UnsafeMutablePointer<UInt64>?
    }

    /// One tile of one source chunk with work in the current phase.
    struct Unit {
        /// Position in the phase's (tileY, tileX) order; orders explosions.
        var ordinal: Int
        let sourceEntry: Int
        let chunk: ChunkPosition
        /// The source chunk's acting state captured at tick start.
        let isActing: Bool
        /// Local bounds of the cells to visit: acting rows of the tile for an
        /// acting chunk, else the tick-start dirty rect intersected with it.
        let minX: Int
        let maxX: Int
        let minY: Int
        let maxY: Int
        let tileX: Int
        let tileY: Int
    }

    /// The material reach audit and parallelism counters of the last phased
    /// tick, for tests and diagnostics.
    struct Diagnostics: Equatable {
        /// Distinct threads that processed at least one unit.
        var threadCount = 0
        var unitsPerPhase = [Int](repeating: 0, count: PhasedChunkTable.phaseCount)
        /// Provisional entries the tick's units needed, committed or recycled.
        var provisionalEntryCount = 0
        /// Largest Chebyshev distance between a processed cell and a cell it
        /// touched; recorded only while the reach audit is on.
        var maxObservedReach = 0
    }

    /// Whether a material acts, as a 0/1 word per raw value, so the merge can
    /// rebuild an acting row without branching.
    let actingBit: UnsafeMutablePointer<UInt64>
    /// Thermal state of a freshly placed cell per material raw value, so
    /// workers do not look up behavior instances for it.
    let initialThermalStates: UnsafeMutablePointer<ThermalCellState>
    private static let rawValueCount = Int(UInt8.max) + 1

    private(set) var entries: [Entry] = []
    /// The chunk behind each entry, for the serial merge and commit only.
    private(set) var chunks: [Simulation.SimulationChunk] = []
    /// Acting rows of every entry, `SimulationGrid.chunkSize` words each,
    /// frozen at phase start: workers read them, the merge refreshes them.
    var actingRows: [UInt64] = []
    var units: [Unit] = []
    /// Global ordinal for each unit across all 4 phases (0..totalUnits-1).
    /// Assigned once before the phase loop for worker-count invariant ordering.
    var unitOrdinals: [Int] = []
    /// Nine entry indices per unit (3 x 3 chunks around the unit's chunk,
    /// row-major from (-1, -1)); -1 where no entry exists.
    var neighbourhoods: [Int32] = []

    private var denseOriginX = 0
    private var denseOriginY = 0
    private var denseWidth = 0
    private var denseHeight = 0
    private var usesDenseIndex = true
    private var denseIndex: [Int32] = []
    private var sparseIndex: [ChunkPosition: Int32] = [:]
    private var recycledChunks: [Simulation.SimulationChunk] = []

    init() {
        precondition(SimulationGrid.chunkSize % Self.tileSize == 0, "tile size must divide the chunk size")
        precondition(2 * Self.maximumReach < Self.tileSize, "same-colour tiles must stay out of each other's reach")
        actingBit = .allocate(capacity: Self.rawValueCount)
        actingBit.initialize(repeating: 0, count: Self.rawValueCount)
        initialThermalStates = .allocate(capacity: Self.rawValueCount)
        initialThermalStates.initialize(repeating: .zero, count: Self.rawValueCount)
        for material in Material.allCases {
            let rawValue = Int(material.rawValue)
            actingBit[rawValue] = MaterialBehavior.acts(for: material) ? 1 : 0
            initialThermalStates[rawValue] = MaterialBehavior.forMaterial(material)
                .initialThermalState(mode: .deterministic)
        }
    }

    deinit {
        actingBit.deinitialize(count: Self.rawValueCount)
        actingBit.deallocate()
        initialThermalStates.deinitialize(count: Self.rawValueCount)
        initialThermalStates.deallocate()
    }

    /// Colour (phase) of a tile; correct for negative tile coordinates.
    static func colour(tileX: Int, tileY: Int) -> Int {
        (tileX & 1) | ((tileY & 1) << 1)
    }

    /// Starts a tick. The index covers the bounding box of `sources` grown by
    /// one chunk, which contains every chunk a unit can reach; it falls back to
    /// a dictionary when that box is much larger than the expected entries.
    func begin(sources: [ChunkPosition]) {
        precondition(entries.isEmpty, "phased table reused without clear()")
        guard let first = sources.first else { return }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for position in sources {
            minX = min(minX, position.x)
            maxX = max(maxX, position.x)
            minY = min(minY, position.y)
            maxY = max(maxY, position.y)
        }
        denseOriginX = minX - 1
        denseOriginY = minY - 1
        denseWidth = maxX - minX + 3
        denseHeight = maxY - minY + 3
        let expectedEntries = sources.count * 9
        usesDenseIndex = denseWidth * denseHeight <= 16 * expectedEntries + 4096
        if usesDenseIndex, denseIndex.count < denseWidth * denseHeight {
            denseIndex = [Int32](repeating: -1, count: denseWidth * denseHeight)
        }
    }

    /// The entry index of `position`, or nil when the table has no entry.
    func index(of position: ChunkPosition) -> Int? {
        if usesDenseIndex {
            let x = position.x - denseOriginX
            let y = position.y - denseOriginY
            guard x >= 0, x < denseWidth, y >= 0, y < denseHeight else { return nil }
            let value = denseIndex[y * denseWidth + x]
            return value < 0 ? nil : Int(value)
        }
        return sparseIndex[position].map(Int.init)
    }

    /// Adds an existing chunk. Writable entries get unique arrays and moved
    /// stamps; read-only entries share the published arrays.
    @discardableResult
    func addExisting(_ chunk: Simulation.SimulationChunk, at position: ChunkPosition, writable: Bool) -> Int {
        guard writable else {
            return append(Entry(
                position: position,
                access: .readOnly,
                cells: chunk.cells.sharedReadBaseAddress(),
                thermalStates: chunk.thermalStates.sharedReadBaseAddress(),
                velocityYQ8: chunk.velocityYQ8.sharedReadBaseAddress(),
                travelRemainderQ8: chunk.travelRemainderQ8.sharedReadBaseAddress(),
                writableCells: nil,
                writableThermalStates: nil,
                writableVelocityYQ8: nil,
                writableTravelRemainderQ8: nil,
                movedStamp: nil
            ), chunk: chunk)
        }
        return appendWritable(chunk, at: position, access: .writable)
    }

    /// Adds a provisional chunk from the recycle pool. It is not part of the
    /// simulation's storage until the owner commits it.
    @discardableResult
    func addProvisional(at position: ChunkPosition) -> Int {
        let chunk = recycledChunks.popLast() ?? Simulation.SimulationChunk()
        return appendWritable(chunk, at: position, access: .provisional)
    }

    /// Returns a provisional chunk that ended the tick empty to the pool,
    /// fully reset.
    func recycle(_ chunk: Simulation.SimulationChunk) {
        guard recycledChunks.count < Self.maximumRecycledChunks else { return }
        chunk.cells.write { $0.withUnsafeMutableBufferPointer { $0.update(repeating: .empty) } }
        chunk.thermalStates.write { $0.withUnsafeMutableBufferPointer { $0.update(repeating: .zero) } }
        chunk.velocityYQ8.write { $0.withUnsafeMutableBufferPointer { $0.update(repeating: 0) } }
        chunk.travelRemainderQ8.write { $0.withUnsafeMutableBufferPointer { $0.update(repeating: 0) } }
        chunk.occupiedCount = 0
        chunk.actingRows.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        chunk.actingCellCount = 0
        chunk.dirtyRect = nil
        chunk.dirtyGeneration = 0
        chunk.lastTouchedTick = 0
        if chunk.movedStamp != nil {
            chunk.movedStamp!.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        }
        recycledChunks.append(chunk)
    }

    /// Drops every entry, unit and chunk reference. Call before any other code
    /// mutates the chunks' arrays.
    func clear() {
        if usesDenseIndex {
            for entry in entries {
                let x = entry.position.x - denseOriginX
                let y = entry.position.y - denseOriginY
                denseIndex[y * denseWidth + x] = -1
            }
        } else {
            sparseIndex.removeAll(keepingCapacity: true)
        }
        entries.removeAll(keepingCapacity: true)
        chunks.removeAll(keepingCapacity: true)
        actingRows.removeAll(keepingCapacity: true)
        units.removeAll(keepingCapacity: true)
        unitOrdinals.removeAll(keepingCapacity: true)
        neighbourhoods.removeAll(keepingCapacity: true)
    }

    /// Fills `neighbourhoods` for the current `units`.
    func resolveNeighbourhoods() {
        neighbourhoods.removeAll(keepingCapacity: true)
        neighbourhoods.reserveCapacity(units.count * 9)
        for unit in units {
            for dy in -1...1 {
                for dx in -1...1 {
                    let position = ChunkPosition(x: unit.chunk.x + dx, y: unit.chunk.y + dy)
                    neighbourhoods.append(index(of: position).map(Int32.init) ?? -1)
                }
            }
        }
    }

    private func appendWritable(_ chunk: Simulation.SimulationChunk, at position: ChunkPosition,
                                access: Access) -> Int {
        let cells = chunk.cells.uniqueBaseAddress()
        let thermalStates = chunk.thermalStates.uniqueBaseAddress()
        let velocityYQ8 = chunk.velocityYQ8.uniqueBaseAddress()
        let travelRemainderQ8 = chunk.travelRemainderQ8.uniqueBaseAddress()
        if chunk.movedStamp == nil {
            chunk.movedStamp = [UInt64](repeating: 0, count: SimulationGrid.cellCount)
        }
        let movedStamp = chunk.movedStamp!.withUnsafeMutableBufferPointer { $0.baseAddress! }
        return append(Entry(
            position: position,
            access: access,
            cells: UnsafePointer(cells),
            thermalStates: UnsafePointer(thermalStates),
            velocityYQ8: UnsafePointer(velocityYQ8),
            travelRemainderQ8: UnsafePointer(travelRemainderQ8),
            writableCells: cells,
            writableThermalStates: thermalStates,
            writableVelocityYQ8: velocityYQ8,
            writableTravelRemainderQ8: travelRemainderQ8,
            movedStamp: movedStamp
        ), chunk: chunk)
    }

    private func append(_ entry: Entry, chunk: Simulation.SimulationChunk) -> Int {
        let index = entries.count
        entries.append(entry)
        chunks.append(chunk)
        actingRows.append(contentsOf: chunk.actingRows)
        if usesDenseIndex {
            let x = entry.position.x - denseOriginX
            let y = entry.position.y - denseOriginY
            precondition(x >= 0 && x < denseWidth && y >= 0 && y < denseHeight,
                         "phased entry outside the sources' neighbourhood")
            denseIndex[y * denseWidth + x] = Int32(index)
        } else {
            sparseIndex[entry.position] = Int32(index)
        }
        return index
    }
}

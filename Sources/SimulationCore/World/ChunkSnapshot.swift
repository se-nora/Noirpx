/// A full chunk in row-major order, with local y increasing upwards.
public struct ChunkSnapshot: Equatable, Sendable {
    public let position: ChunkPosition
    private let _cells: COWArray<Material>
    /// One thermal value per material, using the same row-major indexing.
    private let _thermalStates: COWArray<ThermalCellState>
    /// Deterministic vertical velocity in signed Q8 units per cell.
    private let _velocityYQ8: COWArray<Int32>
    /// Signed sub-cell travel retained between ticks.
    private let _travelRemainderQ8: COWArray<Int32>

    /// The material cells (read-only view).
    public var cells: [Material] { _cells.storage }
    /// The thermal states (read-only view).
    public var thermalStates: [ThermalCellState] { _thermalStates.storage }
    public var velocityYQ8: [Int32] { _velocityYQ8.storage }
    public var travelRemainderQ8: [Int32] { _travelRemainderQ8.storage }

    /// Internal access for COW tests to verify buffer identity (===).
    internal var cellsBuffer: COWArray<Material> { _cells }
    internal var thermalBuffer: COWArray<ThermalCellState> { _thermalStates }
    internal var velocityBuffer: COWArray<Int32> { _velocityYQ8 }
    internal var travelRemainderBuffer: COWArray<Int32> { _travelRemainderQ8 }

    /// Creates a chunk snapshot from raw arrays (for decoding, testing).
    /// Wraps arrays in new COWArray buffers.
    init(position: ChunkPosition, cells: [Material], thermalStates: [ThermalCellState]? = nil,
         velocityYQ8: [Int32]? = nil, travelRemainderQ8: [Int32]? = nil) {
        self.position = position
        self._cells = COWArray(cells)
        self._thermalStates = COWArray(thermalStates ?? Array(repeating: .zero, count: cells.count))
        self._velocityYQ8 = COWArray(velocityYQ8 ?? Array(repeating: 0, count: cells.count))
        self._travelRemainderQ8 = COWArray(travelRemainderQ8 ?? Array(repeating: 0, count: cells.count))
        precondition(self._thermalStates.storage.count == cells.count)
        precondition(self._velocityYQ8.storage.count == cells.count)
        precondition(self._travelRemainderQ8.storage.count == cells.count)
    }
    
    /// Creates a chunk snapshot from existing COWArrays (for COW sharing).
    /// Takes ownership of the COWArrays - they will be shared if clean, copied if dirty.
    init(position: ChunkPosition, cells: COWArray<Material>, thermalStates: COWArray<ThermalCellState>,
         velocityYQ8: COWArray<Int32>? = nil, travelRemainderQ8: COWArray<Int32>? = nil) {
        self.position = position
        self._cells = cells
        self._thermalStates = thermalStates
        self._velocityYQ8 = velocityYQ8 ?? COWArray(Array(repeating: 0, count: cells.storage.count))
        self._travelRemainderQ8 = travelRemainderQ8 ?? COWArray(Array(repeating: 0, count: cells.storage.count))
        precondition(self._thermalStates.storage.count == self._cells.storage.count)
        precondition(self._velocityYQ8.storage.count == self._cells.storage.count)
        precondition(self._travelRemainderQ8.storage.count == self._cells.storage.count)
    }
}
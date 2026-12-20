/// A full chunk in row-major order, with local y increasing upwards.
public struct ChunkSnapshot: Equatable, Sendable {
    public let position: ChunkPosition
    private let _cells: COWArray<Material>.ReadOnly
    /// One thermal value per material, using the same row-major indexing.
    private let _thermalStates: COWArray<ThermalCellState>.ReadOnly
    /// Deterministic vertical velocity in signed Q8 units per cell.
    private let _velocityYQ8: COWArray<Int32>.ReadOnly
    /// Signed sub-cell travel retained between ticks.
    private let _travelRemainderQ8: COWArray<Int32>.ReadOnly

    /// The material cells (read-only view).
    public var cells: [Material] { _cells.storage }
    /// The thermal states (read-only view).
    public var thermalStates: [ThermalCellState] { _thermalStates.storage }
    public var velocityYQ8: [Int32] { _velocityYQ8.storage }
    public var travelRemainderQ8: [Int32] { _travelRemainderQ8.storage }

    /// Internal access for COW tests to verify buffer identity (===).
    internal var cellsBuffer: COWArray<Material> { COWArray(sharing: _cells) }
    internal var thermalBuffer: COWArray<ThermalCellState> { COWArray(sharing: _thermalStates) }
    internal var velocityBuffer: COWArray<Int32> { COWArray(sharing: _velocityYQ8) }
    internal var travelRemainderBuffer: COWArray<Int32> { COWArray(sharing: _travelRemainderQ8) }

    /// Creates a chunk snapshot from raw arrays (for decoding, testing).
    /// Wraps arrays in new COWArray buffers.
    init(position: ChunkPosition, cells: [Material], thermalStates: [ThermalCellState]? = nil,
         velocityYQ8: [Int32]? = nil, travelRemainderQ8: [Int32]? = nil) {
        self.position = position
        self._cells = COWArray(cells).readOnly
        self._thermalStates = COWArray(thermalStates ?? Array(repeating: .zero, count: cells.count)).readOnly
        self._velocityYQ8 = COWArray(velocityYQ8 ?? Array(repeating: 0, count: cells.count)).readOnly
        self._travelRemainderQ8 = COWArray(travelRemainderQ8 ?? Array(repeating: 0, count: cells.count)).readOnly
        precondition(self._thermalStates.storage.count == cells.count)
        precondition(self._velocityYQ8.storage.count == cells.count)
        precondition(self._travelRemainderQ8.storage.count == cells.count)
    }
    
    /// Creates a chunk snapshot from existing COWArrays (for COW sharing).
    /// Takes ownership of the COWArrays - they will be shared if clean, copied if dirty.
    /// Their spare buffers stay with the source.
    init(position: ChunkPosition, cells: COWArray<Material>, thermalStates: COWArray<ThermalCellState>,
         velocityYQ8: COWArray<Int32>? = nil, travelRemainderQ8: COWArray<Int32>? = nil) {
        self.position = position
        self._cells = cells.readOnly
        self._thermalStates = thermalStates.readOnly
        self._velocityYQ8 = (velocityYQ8 ?? COWArray(Array(repeating: 0, count: cells.storage.count))).readOnly
        self._travelRemainderQ8 = (travelRemainderQ8 ?? COWArray(Array(repeating: 0, count: cells.storage.count)))
            .readOnly
        precondition(self._thermalStates.storage.count == self._cells.storage.count)
        precondition(self._velocityYQ8.storage.count == self._cells.storage.count)
        precondition(self._travelRemainderQ8.storage.count == self._cells.storage.count)
    }

    /// True when `other` is at the same position and holds the very same four
    /// buffers. Equal identity means equal contents while either value holds
    /// the buffers: a live chunk writing a buffer a snapshot still references
    /// first moves to a buffer nothing else references (`COWArray.ensureUnique`).
    internal func sharesStorage(with other: ChunkSnapshot) -> Bool {
        position == other.position
            && cellsBuffer.bufferIdentity == other.cellsBuffer.bufferIdentity
            && thermalBuffer.bufferIdentity == other.thermalBuffer.bufferIdentity
            && velocityBuffer.bufferIdentity == other.velocityBuffer.bufferIdentity
            && travelRemainderBuffer.bufferIdentity == other.travelRemainderBuffer.bufferIdentity
    }
}
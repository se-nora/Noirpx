/// A full chunk in row-major order, with local y increasing upwards.
public struct ChunkSnapshot: Equatable, Sendable {
    public let position: ChunkPosition
    private let _cells: COWArray<Material>
    /// One thermal value per material, using the same row-major indexing.
    private let _thermalStates: COWArray<ThermalCellState>

    /// The material cells (read-only view).
    public var cells: [Material] { _cells.storage }
    /// The thermal states (read-only view).
    public var thermalStates: [ThermalCellState] { _thermalStates.storage }

    /// Internal access for COW tests to verify buffer identity (===).
    internal var cellsBuffer: COWArray<Material> { _cells }
    internal var thermalBuffer: COWArray<ThermalCellState> { _thermalStates }

    /// Creates a chunk snapshot from raw arrays (for decoding, testing).
    /// Wraps arrays in new COWArray buffers.
    init(position: ChunkPosition, cells: [Material], thermalStates: [ThermalCellState]? = nil) {
        self.position = position
        self._cells = COWArray(cells)
        self._thermalStates = COWArray(thermalStates ?? Array(repeating: .zero, count: cells.count))
        precondition(self._thermalStates.storage.count == cells.count)
    }
    
    /// Creates a chunk snapshot from existing COWArrays (for COW sharing).
    /// Takes ownership of the COWArrays - they will be shared if clean, copied if dirty.
    init(position: ChunkPosition, cells: COWArray<Material>, thermalStates: COWArray<ThermalCellState>) {
        self.position = position
        self._cells = cells
        self._thermalStates = thermalStates
        precondition(self._thermalStates.storage.count == self._cells.storage.count)
    }
}
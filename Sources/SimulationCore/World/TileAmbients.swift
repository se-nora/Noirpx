/// The ambient temperatures of a chunk's four tiles, in the order of `WarmTileRows`.
struct TileAmbients: Equatable, Sendable {
    private var tiles: SIMD4<Int16>

    init(uniform temperature: Int16) {
        tiles = SIMD4(repeating: temperature)
    }

    /// The tile in the chunk's `tileColumn` and `tileRow`.
    @inline(__always)
    subscript(tileColumn: Int, tileRow: Int) -> Int16 {
        get { tiles[tileRow * PhasedChunkTable.tilesPerChunkSide + tileColumn] }
        set { tiles[tileRow * PhasedChunkTable.tilesPerChunkSide + tileColumn] = newValue }
    }

    /// The tile that holds the cell at `index` of the chunk.
    @inline(__always)
    subscript(cellIndex index: Int) -> Int16 {
        self[index % SimulationGrid.chunkSize / PhasedChunkTable.tileSize,
             index / SimulationGrid.chunkSize / PhasedChunkTable.tileSize]
    }

    /// The state a freshly placed cell of `material` has at `index` of the
    /// chunk. An empty cell carries none.
    @inline(__always)
    func startState(of material: Material, atIndex index: Int) -> ThermalCellState {
        PhasedWorker.storedThermalState(nil, of: material, ambient: self[cellIndex: index])
    }

    /// The start states of a whole chunk of freshly placed `cells`.
    func startStates(of cells: [Material]) -> [ThermalCellState] {
        cells.indices.map { startState(of: cells[$0], atIndex: $0) }
    }
}

/// Which tile rows of a chunk may hold a cell that is off its tile's ambient
/// temperature or carries latent heat: 32 bits for each of the chunk's four
/// tiles. The heat exchange pass looks only at these rows.
///
/// A set bit without such a cell costs one scan, which clears it, and never
/// changes a result. A missing bit would freeze a warm cell, so every write of a
/// thermal state goes through `note`.
struct WarmTileRows: Equatable, Sendable {
    private(set) var tiles = SIMD4<UInt32>()

    @inline(__always)
    var isEmpty: Bool { tiles == SIMD4<UInt32>() }

    /// Rows of the tile in the chunk's `tileColumn` and `tileRow`, bit 0 lowest.
    @inline(__always)
    subscript(tileColumn: Int, tileRow: Int) -> UInt32 {
        get { tiles[tileRow * PhasedChunkTable.tilesPerChunkSide + tileColumn] }
        set { tiles[tileRow * PhasedChunkTable.tilesPerChunkSide + tileColumn] = newValue }
    }

    /// Records the state written to the occupied cell at `index` of its chunk,
    /// whose tiles have `ambients`. An empty cell has no temperature: callers
    /// leave it out.
    @inline(__always)
    mutating func note(_ state: ThermalCellState, atIndex index: Int, ambients: TileAmbients) {
        guard !state.isAtRest(ambient: ambients[cellIndex: index]) else { return }
        let x = index % SimulationGrid.chunkSize
        let y = index / SimulationGrid.chunkSize
        self[x / PhasedChunkTable.tileSize, y / PhasedChunkTable.tileSize]
            |= UInt32(1) << UInt32(y % PhasedChunkTable.tileSize)
    }

    @inline(__always)
    mutating func formUnion(_ other: WarmTileRows) {
        tiles |= other.tiles
    }
}

/// Where a world takes its ambient temperature from: the temperature a cell
/// settles at when nothing else heats or cools it. One value per scheduling tile
/// (32 x 32 cells), taken at the tile's centre cell.
///
/// A band lookup costs noise, so each chunk keeps the values of its own tiles
/// (`TileAmbients`), and everything that runs per cell reads those. The field is
/// derived from the level or the world seed: it is neither saved nor part of the
/// digest.
enum AmbientField: Equatable, Sendable {
    /// The same temperature everywhere (a Cave Run level, a sandbox world).
    case uniform(Int16)
    /// The temperature of the streamed world's depth bands.
    case streamedBands(StreamedWorldGenerator)

    /// The ambient temperature of one tile, as `ThermalCellState.temperature`.
    func temperature(tileX: Int, tileY: Int) -> Int16 {
        switch self {
        case .uniform(let temperature):
            return temperature
        case .streamedBands(let generator):
            let tileSize = PhasedChunkTable.tileSize
            return generator.ambientTemperature(at: CellPosition(x: tileX * tileSize + tileSize / 2,
                                                                 y: tileY * tileSize + tileSize / 2))
        }
    }

    /// The values of the four tiles of the chunk at `position`.
    func tileAmbients(of position: ChunkPosition) -> TileAmbients {
        if case .uniform(let temperature) = self { return TileAmbients(uniform: temperature) }
        let tilesPerSide = PhasedChunkTable.tilesPerChunkSide
        var ambients = TileAmbients(uniform: 0)
        for row in 0..<tilesPerSide {
            for column in 0..<tilesPerSide {
                ambients[column, row] = temperature(tileX: position.x * tilesPerSide + column,
                                                    tileY: position.y * tilesPerSide + row)
            }
        }
        return ambients
    }

    /// Two streamed fields are equal when their seeds are: the seed sets the bands.
    static func == (lhs: AmbientField, rhs: AmbientField) -> Bool {
        switch (lhs, rhs) {
        case (.uniform(let left), .uniform(let right)): return left == right
        case (.streamedBands(let left), .streamedBands(let right)): return left.seed == right.seed
        case (.uniform, .streamedBands), (.streamedBands, .uniform): return false
        }
    }
}

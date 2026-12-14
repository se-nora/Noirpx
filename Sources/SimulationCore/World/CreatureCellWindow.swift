/// Generated materials of a chunk and `creatureRuleMargin` cells around it
/// (72 × 72): every cell the spawn plan of the chunk reads.
struct CreatureCellWindow {
    let rect: CellRect
    /// `generator.materials(in: rect)`, row-major from the lowest row.
    let cells: [Material]

    init(generator: StreamedWorldGenerator, chunk: ChunkPosition) {
        let size = SimulationGrid.chunkSize
        let margin = StreamedWorldGenerator.creatureRuleMargin
        rect = CellRect(minX: chunk.x * size - margin, minY: chunk.y * size - margin,
                        maxX: chunk.x * size + size - 1 + margin, maxY: chunk.y * size + size - 1 + margin)
        cells = generator.materials(in: rect)
    }

    /// The material at (x, y), which must lie inside `rect`.
    func material(_ x: Int, _ y: Int) -> Material {
        precondition(rect.contains(CellPosition(x: x, y: y)), "(\(x), \(y)) outside the creature cell window")
        return cells[(y - rect.minY) * (rect.maxX - rect.minX + 1) + (x - rect.minX)]
    }

    /// The chunk's own cells, row-major from the lowest row: the window
    /// without its margin.
    var chunkCells: [Material] {
        let size = SimulationGrid.chunkSize
        let margin = StreamedWorldGenerator.creatureRuleMargin
        let width = rect.maxX - rect.minX + 1
        var chunk: [Material] = []
        chunk.reserveCapacity(size * size)
        for row in margin..<(margin + size) {
            let start = row * width + margin
            chunk.append(contentsOf: cells[start..<(start + size)])
        }
        return chunk
    }
}

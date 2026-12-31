/// Residency bookkeeping of a residency-gated `Simulation`: which chunks are
/// resident (may hold cells) and which were written from outside the material
/// pass since they became resident. Also validates and normalizes chunk
/// content crossing the residency boundary. Holds no simulation storage.
struct StreamedResidency {
    private(set) var resident: Set<ChunkPosition> = []
    private(set) var externallyWritten: Set<ChunkPosition> = []
    let worldRect: ChunkRegion

    init(worldRect: ChunkRegion) {
        self.worldRect = worldRect
    }

    mutating func markResident(_ position: ChunkPosition, externallyModified: Bool) {
        resident.insert(position)
        if externallyModified {
            externallyWritten.insert(position)
        }
    }

    /// Unmarks residency; returns and clears the chunk's external-write flag.
    mutating func markEvicted(_ position: ChunkPosition) -> Bool {
        resident.remove(position)
        return externallyWritten.remove(position) != nil
    }

    mutating func flagExternalWrite(_ position: ChunkPosition) {
        externallyWritten.insert(position)
    }

    /// Fail-closed validation of content to install. Returns nil when every
    /// cell is empty (nothing to allocate); otherwise a chunk sharing the
    /// content's buffers in tiles of `tileAmbients`, with its occupancy, acting
    /// cells, warm tile rows and a full dirty rect computed in one scan.
    static func validatedChunk(from content: ChunkSnapshot,
                               tileAmbients: TileAmbients) throws -> Simulation.SimulationChunk? {
        let cells = content.cells
        guard cells.count == SimulationGrid.cellCount else {
            throw StreamedWorldError.malformedChunkContent(content.position)
        }
        let thermalStates = content.thermalStates
        let velocities = content.velocityYQ8
        let remainders = content.travelRemainderQ8
        let width = SimulationGrid.chunkSize
        var occupied = 0
        var acting = 0
        var actingRows = [UInt64](repeating: 0, count: width)
        var warmTileRows = WarmTileRows()
        for index in 0..<cells.count {
            let material = cells[index]
            guard material != .empty else {
                guard thermalStates[index] == .zero, velocities[index] == 0, remainders[index] == 0 else {
                    throw StreamedWorldError.malformedChunkContent(content.position)
                }
                continue
            }
            occupied += 1
            warmTileRows.note(thermalStates[index], atIndex: index, ambients: tileAmbients)
            if MaterialBehavior.acts(for: material) {
                acting += 1
                actingRows[index / width] |= UInt64(1) << UInt64(index % width)
            }
        }
        guard occupied > 0 else { return nil }
        let chunk = Simulation.SimulationChunk(cells: content.cellsBuffer,
                                               thermalStates: content.thermalBuffer,
                                               velocityYQ8: content.velocityBuffer,
                                               travelRemainderQ8: content.travelRemainderBuffer,
                                               tileAmbients: tileAmbients)
        chunk.occupiedCount = occupied
        chunk.actingCellCount = acting
        chunk.actingRows = actingRows
        chunk.warmTileRows = warmTileRows
        chunk.dirtyRect = Simulation.ChunkRect(minX: 0, maxX: width - 1, minY: 0, maxY: width - 1)
        return chunk
    }

    /// Zeroes the thermal and motion state of empty cells. Returns `content`
    /// itself, sharing its buffers, when it is already normal. Defensive: the
    /// simulation's writers already clear empty cells, so stored content
    /// normally passes through unchanged.
    static func normalized(_ content: ChunkSnapshot) -> ChunkSnapshot {
        let cells = content.cells
        var thermalStates = content.thermalStates
        var velocities = content.velocityYQ8
        var remainders = content.travelRemainderQ8
        var changed = false
        for index in 0..<cells.count where cells[index] == .empty {
            if thermalStates[index] != .zero {
                thermalStates[index] = .zero
                changed = true
            }
            if velocities[index] != 0 {
                velocities[index] = 0
                changed = true
            }
            if remainders[index] != 0 {
                remainders[index] = 0
                changed = true
            }
        }
        guard changed else { return content }
        return ChunkSnapshot(position: content.position, cells: cells, thermalStates: thermalStates,
                             velocityYQ8: velocities, travelRemainderQ8: remainders)
    }
}

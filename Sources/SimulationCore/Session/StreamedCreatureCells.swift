/// A streamed world's cells: a cell outside the resident chunks reads as
/// `.sanctuaryWall`, which nothing walks into or digs, and refuses writes.
struct StreamedCreatureCells: CreatureCells {
    func material(at position: CellPosition, in simulation: Simulation) -> Material {
        simulation.isResident(ChunkPosition(cell: position)) ? simulation.materialForGameplay(at: position) : .sanctuaryWall
    }

    func acceptsWrite(at position: CellPosition, in simulation: Simulation) -> Bool {
        simulation.isResident(ChunkPosition(cell: position))
    }
}

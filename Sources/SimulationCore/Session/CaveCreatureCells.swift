/// A Cave Run's cells: every cell is loaded, so a creature sees the gameplay
/// material and may write anywhere.
struct CaveCreatureCells: CreatureCells {
    func material(at position: CellPosition, in simulation: Simulation) -> Material {
        simulation.materialForGameplay(at: position)
    }

    func acceptsWrite(at position: CellPosition, in simulation: Simulation) -> Bool {
        true
    }
}

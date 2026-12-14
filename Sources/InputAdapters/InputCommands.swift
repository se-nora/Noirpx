import SimulationCore

/// A one-shot flask operation at a cell.
public enum FluidAction: Sendable, Equatable, Codable {
    case collect(at: CellPosition)
    case pour(at: CellPosition)
    case throwFlask(at: CellPosition)
}

/// A one-shot crafting operation.
public enum CraftingAction: Sendable, Equatable, Codable {
    case tryCraft
    case placeInGrid(index: Int, material: Material)
    case clearGridSlot(index: Int)
    case toggleGrid
}

/// A one-shot request that changes the course of the run.
public enum RunControlRequest: Sendable, Equatable, Codable {
    case restart(newSeed: Bool)
    case newRun(seed: UInt64?, modifiers: RunModifiers)
    case nextLevel
    case exitSanctuary
    case purchaseSanctuaryOffer(offerId: String)
}

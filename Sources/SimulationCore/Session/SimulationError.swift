public enum SimulationError: Error, Equatable {
    case tickOverflow
    case commandTickNotInFuture
    case positionOutOfBounds(CellPosition)
    case worldGenerationFailed
    /// A level that needs a boss arena has no place for one, or an authored
    /// arena does not fit its world.
    case bossArenaPlacementFailed
    /// A phased schedule was requested with a worker count outside
    /// `1...SimulationSchedule.maximumWorkerCount`.
    case invalidWorkerCount(Int)
}

public enum SimulationError: Error, Equatable {
    case tickOverflow
    case commandTickNotInFuture
    case positionOutOfBounds(CellPosition)
    case worldGenerationFailed
    /// A phased schedule was requested with a worker count outside
    /// `1...SimulationSchedule.maximumWorkerCount`.
    case invalidWorkerCount(Int)
}

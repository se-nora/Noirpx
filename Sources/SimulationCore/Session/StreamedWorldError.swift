/// Why a streamed-world call was rejected. Every throw leaves the world, its
/// simulation and its modified-chunk store unchanged.
public enum StreamedWorldError: Error, Equatable {
    // MARK: World driver (`StreamedWorld`)

    /// The install budget is outside 1...`StreamedWorld.maxInstallsPerTick`.
    case invalidInstallBudget(Int)
    /// The focus cell lies outside `StreamedWorld.worldCells`.
    case focusOutsideWorld(CellPosition)
    /// The focus moved more than `StreamedWorld.maxFocusStepPerTick` cells on
    /// an axis in one step; `recenter(on:)` is the only jump.
    case focusStepTooLarge(from: CellPosition, to: CellPosition)
    /// `advance(focus:)` before the first `recenter(on:)` or `stream(focus:)`.
    case notStarted
    /// `recenter(on:)` while material commands or explosions are still queued.
    case commandsPending
    /// A command for a tick other than the next one.
    case commandTickNotNext(UInt64)
    /// A command, projectile origin, dig or explosion at a non-resident cell.
    case positionNotResident(CellPosition)
    /// The planned resident set would exceed a residency ceiling.
    case ceilingExceeded(StreamedWorld.Stats)
    /// The visible range of a priority step does not hold the focus chunk, or
    /// reaches past `StreamedWorld.visibleRadius` chunks from it on an axis.
    case invalidVisibleRegion(ChunkRegion)
    /// An in-world chunk of the visible range of a priority step is missing
    /// from the priority map or is not `.critical`; the first in (y, x) order.
    case visibleChunkNotCritical(ChunkPosition)

    // MARK: Residency-gated `Simulation`

    /// A residency call on a simulation built without a streaming world rect.
    case notResidencyGated
    /// Saving or loading a residency-gated simulation.
    case unsupportedForStreamedWorld
    case chunkOutsideWorld(ChunkPosition)
    case chunkAlreadyResident(ChunkPosition)
    case chunkNotResident(ChunkPosition)
    /// Installed content without 4,096 cells, or with an empty cell that
    /// carries thermal or motion state.
    case malformedChunkContent(ChunkPosition)
    /// A gated `advance` without an active chunk region.
    case activeRegionRequired
    /// A gated `advance` whose active region holds this non-resident chunk.
    case activeRegionNotResident(ChunkPosition)
}

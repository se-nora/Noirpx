/// One contiguous part of a tick, in the order the parts run. The cases cover a
/// tick without gaps, so a host that times the boundaries gets rows that add up
/// to the whole tick. A new pass must add a case here and report its end.
///
/// `Simulation.tickPassHook` reports the cases up to `chunkSleep`; the last two
/// belong to `CaveRun.advance`. Raw values are dense and start at 0.
public enum TickPass: Int, CaseIterable, Sendable {
    /// Commands, chunk storage and spare upkeep, brush strokes, entity
    /// commands, material throws, tracker setup, contact candidate reset.
    case prelude
    /// Serial setup of the material pass: sources, sorting, the units and
    /// neighbourhoods of each phase.
    case materialSetup
    /// The parallel worker run of one phase, dispatch and join included.
    case materialWorkers
    /// Merging one phase's worker results.
    case materialMerge
    /// Releasing the setup scratch, then committing the material pass's chunk
    /// table and its diagnostics.
    case tableCommit
    /// Chunk flow publication, then supported splashes and contact events.
    case flowAndContacts
    /// The exchange of heat between cells and with their surroundings, the
    /// phase changes it causes included.
    case thermalExchange
    /// The painted blast, the pending explosions and marking their cells moved.
    case explosions
    case projectiles
    case debris
    case rigidBodies
    /// Publishing the tick number and keeping or replacing the blast flash.
    case flashRetention
    /// The loop over allocated chunks that puts untouched ones to sleep.
    case chunkSleep
    /// The snapshot `CaveRun.advance` takes for its character step.
    case snapshotAssembly
    /// The rest of `CaveRun.advance`, before and after the simulation tick.
    case runLogic
}

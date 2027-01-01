/// Why `StreamedRunCodec` refused to encode a run or decode bytes. A separate
/// type from `SaveError`, whose consumers switch over it exhaustively.
public enum StreamedRunSaveError: Error, Equatable, Sendable {
    /// The bytes end inside the named section.
    case truncated(StreamedRunSaveSection)
    case badMagic
    case unknownFormatVersion(UInt16)
    case terrainVersionMismatch(UInt16)
    /// The input is longer than `StreamedRunCodec.maximumEncodedByteCount`.
    case oversizedInput(Int)
    /// Bytes left after the killed record.
    case trailingBytes(Int)
    case invalidStart
    case focusOutsideWorld
    /// The focus is not the clamped camera center of the character.
    case focusMismatch
    /// A chunk the next tick simulates is not resident.
    case simulatedRegionNotResident(ChunkPosition)
    /// A body cell lies outside `Simulation.coordinateBounds`.
    case characterOutOfBounds
    case invalidCharacterField(StreamedRunCharacterField)
    /// Vitals the run's rules cannot reach (`StreamedRunSaveLimits.validateVitals`),
    /// an unknown outcome or cause code, or a dead run with queued writes.
    case invalidVitals(StreamedRunVitalsField)
    /// (Encoding) No wand controller to save with the run.
    case missingWand
    /// A wand the format cannot hold or a restore would not rebuild
    /// (`StreamedRunSaveLimits.validateWandShape` and its siblings).
    case invalidWand(StreamedRunWandField)
    /// A well-formed slot blueprint id this build's `RecipeRegistry` does not know.
    case unknownBlueprintId(String)
    case commandCountAboveLimit(Int)
    case invalidCommand
    /// A queued command or the painted blast's center is not resident.
    case commandNotResident(CellPosition)
    /// More than 65,536 queued strokes.
    case paintStrokeCountAboveLimit(Int)
    /// The strokes' summed brush cost (row-box cells) passed 2,097,152 at
    /// this value.
    case brushCostAboveLimit(Int)
    /// Brush work the format cannot hold: a radius outside
    /// `1...BrushShape.maxRadius`, a stroke spanning more than 4,096 cells on
    /// an axis, a cell outside `Simulation.coordinateBounds`, a blast flag
    /// other than 0 or 1, work after the last tick, or (encoding) a queue the
    /// run's brush API would not rebuild, or a queued explosion.
    case invalidBrush
    case chunkOutsideWorld(ChunkPosition)
    /// A chunk listed twice in the resident list or the store, or in both.
    case duplicateChunk(ChunkPosition)
    /// A resident chunk listed after a chunk that follows it in (y, x) order.
    case nonCanonicalChunkOrder(ChunkPosition)
    /// The resident set breaks a residency ceiling.
    case residentAboveCeiling
    case storeBoundMismatch(Int)
    case storedCountAboveBound(Int)
    case invalidRevertedCount
    case unknownMaterial(UInt8)
    case invalidThermalState(ChunkPosition)
    case invalidMotionState(ChunkPosition)
    /// A chunk entry or content breaks the layout (flag, kind, entry count
    /// or index).
    case malformedChunk(ChunkPosition)
    /// A flow entry repeats a chunk or breaks (y, x) order, lies on a chunk
    /// that is not resident, or has a component beyond
    /// `±FlowVelocity.maximumMagnitudeQ8`.
    case invalidChunkFlow(ChunkPosition)
    /// Debris a streamed simulation cannot hold (`DebrisState.firstInvalidId`):
    /// the first bad particle's id, or 0 for a bad count, next debris id or
    /// queued throw.
    case invalidDebris(id: UInt64)
    /// Gold a streamed run cannot hold (`StreamedRunSaveLimits.validateGold`).
    case invalidGold(StreamedRunGoldField)
    /// A killed record a streamed run cannot hold
    /// (`StreamedRunSaveLimits.validateKilledSpawns`).
    case invalidKilledSpawns(StreamedRunKilledSpawnField)
    /// Validated values the world still refused to restore from.
    case restoreFailed(String)
}

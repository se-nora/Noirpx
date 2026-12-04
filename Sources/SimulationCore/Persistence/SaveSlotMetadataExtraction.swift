import Foundation
import GamePersistence
import SimulationCore

/// Extraction of `SaveSlotMetadata` from a live `CaveRun` for save-slot UI previews.
/// This lives in SimulationCore so it has access to `CaveRun` internals while
/// `GamePersistence` stays simulation-agnostic.
public struct SaveSlotMetadataExtraction {
    public init() {}

    /// Builds `SaveSlotMetadata` from a live `CaveRun`.
    /// - Parameters:
    ///   - run: The cave run to extract metadata from.
    ///   - slot: Save slot index (1...3).
    ///   - date: Save timestamp (typically `Date()`).
    ///   - fileSize: Encoded save byte count (from `SaveCodec.encode` output).
    /// - Returns: Populated `SaveSlotMetadata` ready for `SaveStore.save`.
    public func metadata(
        from run: CaveRun,
        slot: Int,
        date: Date,
        fileSize: Int
    ) -> SaveSlotMetadata {
        let depthY = run.character.position.y - run.world.spawn.y
        let playTimeTicks = run.currentTick - run.runStartTick

        return SaveSlotMetadata(
            slotIndex: slot,
            seed: run.seed,
            level: run.level,
            biomeName: run.biomeName,
            depthY: depthY,
            runGold: run.runGold,
            playTimeTicks: playTimeTicks,
            saveDate: date,
            formatVersion: SaveCodec.v4FormatVersion,
            fileSize: fileSize
        )
    }
}

extension SaveSlotMetadata {
    /// Convenience factory to create metadata directly from a `CaveRun`.
    /// - Parameters:
    ///   - run: The cave run to extract metadata from.
    ///   - slot: Save slot index (1...3).
    ///   - date: Save timestamp (typically `Date()`).
    ///   - fileSize: Encoded save byte count (from `SaveCodec.encode` output).
    /// - Returns: Populated `SaveSlotMetadata` ready for `SaveStore.save`.
    public static func from(
        run: CaveRun,
        slot: Int,
        date: Date,
        fileSize: Int
    ) -> SaveSlotMetadata {
        SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: date, fileSize: fileSize)
    }
}
import Foundation
import GamePersistence

/// Extraction of `SaveSlotMetadata` from a live `CaveRun` or `StreamedRun` for
/// save-slot UI previews. This lives in SimulationCore so it has access to run internals while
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
        var sanctuaryNextLevel: Int?
        if case .inSanctuary(let visit) = run.sanctuaryState { sanctuaryNextLevel = visit.level }
        return SaveSlotMetadata(
            slotIndex: slot,
            seed: run.seed,
            level: run.level,
            biomeName: run.biomeName,
            depthY: depthY,
            runGold: run.runGold,
            playTimeTicks: run.playTimeTicks,
            saveDate: date,
            formatVersion: SaveCodec.runFormatVersion,
            fileSize: fileSize,
            health: run.health,
            maxHealth: run.maxHealth + run.perkMaxHealthBonus,
            wandSummary: run.wands.first.map(Self.wandSummary),
            sanctuaryNextLevel: sanctuaryNextLevel
        )
    }

    /// Builds `SaveSlotMetadata` from a live `StreamedRun`: depth below the
    /// world's top edge (as the HUD shows it), the band's biome name, and the
    /// run's gold total and tick as its play time. Level and the preview fields
    /// have no streamed counterpart and stay 0 or nil.
    /// - Parameters:
    ///   - run: The streamed run to extract metadata from.
    ///   - slot: Save slot index (1...3).
    ///   - date: Save timestamp (typically `Date()`).
    ///   - fileSize: Encoded save byte count (from `StreamedRunCodec.encode` output).
    /// - Returns: Populated `SaveSlotMetadata` ready for `SaveStore.save`.
    public func metadata(
        from run: StreamedRun,
        slot: Int,
        date: Date,
        fileSize: Int
    ) -> SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: slot,
            seed: run.seed,
            level: 0,
            biomeName: run.biomeName,
            depthY: StreamedWorld.worldCells.maxY - run.character.position.y,
            runGold: run.runGold,
            playTimeTicks: run.currentTick,
            saveDate: date,
            formatVersion: StreamedRunCodec.formatVersion,
            fileSize: fileSize,
            runKind: .streamed
        )
    }

    /// The first spell in slot order plus the count of the others
    /// ("Firebolt +2"), or "No spells".
    static func wandSummary(_ wand: Wand) -> String {
        let names = wand.slots.compactMap { $0?.blueprint.name }
        guard let first = names.first else { return "No spells" }
        return names.count == 1 ? first : "\(first) +\(names.count - 1)"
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

    /// Convenience factory to create metadata directly from a `StreamedRun`.
    /// - Parameters:
    ///   - run: The streamed run to extract metadata from.
    ///   - slot: Save slot index (1...3).
    ///   - date: Save timestamp (typically `Date()`).
    ///   - fileSize: Encoded save byte count (from `StreamedRunCodec.encode` output).
    /// - Returns: Populated `SaveSlotMetadata` ready for `SaveStore.save`.
    public static func from(
        run: StreamedRun,
        slot: Int,
        date: Date,
        fileSize: Int
    ) -> SaveSlotMetadata {
        SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: date, fileSize: fileSize)
    }
}
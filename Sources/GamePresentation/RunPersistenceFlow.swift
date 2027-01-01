import Foundation
import GamePersistence
import SimulationCore

/// Why a save request was refused before anything was written. The messages
/// are ASCII so they render in `BitmapFont` as they are.
public enum RunSaveRefusal: Error, LocalizedError, Equatable, Sendable {
    case hardcore
    case noActiveRun
    /// The character is dead; a save would resume a run that has ended.
    case died

    /// The refusal as a player reads it.
    public var playerText: String {
        switch self {
        case .hardcore: return "Hardcore runs cannot be saved"
        case .noActiveRun: return "No run to save"
        case .died: return "Run has ended"
        }
    }

    public var errorDescription: String? { playerText }
}

/// Builds the save state of a live run. Pure: reads the run and the wand
/// controller, writes nothing.
public enum RunSavePreparation {
    /// Builds per-wand runtime states and calls `run.makeSaveState`.
    /// A hardcore run (`makeSaveState` returns nil) throws `.hardcore`; a dead
    /// run throws `.died`. Other errors pass through.
    public static func saveState(run: CaveRun, wandController wc: WandController) throws -> RunSaveState {
        // One runtime state per wand (wands[0] active, wands[1] secondary).
        // Active wand carries live runtime state; secondary wands use defaults.
        let activeRuntime = WandController.WandRuntimeState(
            manaCurrent: wc.manaPool.current,
            cooldowns: wc.saveRuntimeState().cooldowns,
            castState: .idle,
            nextSlotIndex: 0,
            rngState: run.seed,
            modifierQueue: [],
            pendingAimOffsets: []
        )
        let runtimeStates = run.wands.indices.map { idx in
            idx == 0 ? activeRuntime : WandController.WandRuntimeState(
                manaCurrent: 100,
                cooldowns: Array(repeating: 0, count: run.wands[idx].slots.count),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: run.seed,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }
        guard let state = try run.makeSaveState(wandRuntime: runtimeStates) else {
            throw RunSaveRefusal.hardcore
        }
        guard run.outcome == .playing else { throw RunSaveRefusal.died }
        return state
    }

    /// Encodes a live streamed run with its wand. A dead run throws `.died`
    /// before encoding, so it never reaches a slot; codec errors (among them
    /// `.missingWand` when `wands` is nil) pass through.
    public static func streamedSaveBytes(run: StreamedRun, wands: WandController?) throws -> [UInt8] {
        guard run.vitals.outcome == .playing else { throw RunSaveRefusal.died }
        return try StreamedRunCodec().encode(run, wands: wands)
    }
}

/// What a failed load says about the slot file it came from.
public enum RunLoadFailureKind: Equatable, Sendable {
    /// The bytes themselves cannot be restored into a run.
    case damagedContent
    /// Anything else, including version refusals and unknown creature, biome
    /// hazard, material or blueprint identifiers, which an intact newer save can carry.
    case notContent

    public init(_ error: any Error) {
        if let streamedError = error as? StreamedRunSaveError {
            // On load, pending-work refusals mean the bytes are bad.
            switch streamedError.persistenceCategory {
            case .otherGameVersion: self = .notContent
            case .damagedBytes, .pendingWork: self = .damagedContent
            }
            return
        }
        guard let saveError = error as? SaveError else {
            self = .notContent
            return
        }
        // No `default`: a new `SaveError` case must be classified here.
        switch saveError {
        case .unknownFormatVersion, .unsupportedRulesVersion, .unsupportedDigestVersion,
             .unsupportedFlags:
            self = .notContent
        // New kinds and materials ship without a version bump (`Material.crystal` did), so an older build
        // sharing the save folder sees them in an intact save.
        case .creatureKindUnknown, .biomeHazardKindUnknown, .invalidBlueprintId, .unknownMaterial:
            self = .notContent
        case .truncatedInput, .badMagic, .payloadSizeMismatch, .oversizedPayload, .oversizedCount,
             .chunkCountMismatch, .duplicateChunk, .nonCanonicalChunkOrder, .nonCanonicalCommandOrder,
             .outOfRangeChunk, .outOfRangeCell, .invalidCellEntry, .invalidMotionState,
             .commandTickNotInFuture, .invalidCommandFlag, .invalidGameplayField, .digestMismatch,
             .payloadChecksumMismatch,
             .invalidChunkFlow, .invalidDebris, .unsupportedWandCount, .worldMetadataMismatch, .malformedChunk, .wandCountOutOfRange, .levelOutOfRange,
             .worldHeightOutOfRange, .worldWidthOutOfRange, .worldDimensionProductOutOfRange,
             .duplicateCreatureIds, .flaskCountOutOfRange, .flaskEntryCountOutOfRange,
             .flaskTotalCountOutOfRange, .wandNextSlotIndexOutOfRange, .wandActiveSlotIndexOutOfRange,
             .biomeHazardSizeOutOfRange, .excessiveEmptyChunks, .invalidPickup, .duplicatePickupIds:
            self = .damagedContent
        }
    }
}

/// What a `StreamedRunCodec` refusal says to a player.
public enum StreamedSaveErrorCategory: Equatable, Sendable {
    /// An intact save another build wrote: a format, terrain or material it
    /// does not know.
    case otherGameVersion
    /// Bytes that cannot be restored into a run.
    case damagedBytes
    /// Brush or command work queued for the next tick that a save cannot
    /// hold yet (a queued explosion among it); only a save meets it from a
    /// live run, and it clears within a few ticks.
    case pendingWork
}

extension StreamedRunSaveError {
    /// The refusal's category. No `default`: a new case must be classified here.
    public var persistenceCategory: StreamedSaveErrorCategory {
        switch self {
        case .unknownFormatVersion, .terrainVersionMismatch, .unknownMaterial, .unknownBlueprintId:
            return .otherGameVersion
        case .invalidBrush, .brushCostAboveLimit, .paintStrokeCountAboveLimit, .commandCountAboveLimit:
            return .pendingWork
        case .truncated, .badMagic, .oversizedInput, .trailingBytes, .invalidStart, .focusOutsideWorld,
             .focusMismatch, .simulatedRegionNotResident, .characterOutOfBounds, .invalidCharacterField,
             .invalidVitals, .missingWand, .invalidWand, .invalidCommand, .commandNotResident, .chunkOutsideWorld,
             .duplicateChunk, .nonCanonicalChunkOrder, .residentAboveCeiling, .storeBoundMismatch,
             .storedCountAboveBound, .invalidRevertedCount, .invalidThermalState, .invalidMotionState, .malformedChunk,
             .invalidChunkFlow, .invalidDebris, .invalidGold, .invalidKilledSpawns, .restoreFailed:
            return .damagedBytes
        }
    }
}

/// In-memory record of slots whose content failed to load although the file
/// header reads healthy; such a slot is listed as corrupted. A mark holds an
/// identity key of the failed slot file, compared by identity and never by
/// bytes, so a good save written over the slot is never offered for deletion.
public struct CorruptedSlotMarks: Equatable, Sendable {
    /// Slot to the identity key of the slot file whose load failed.
    private var content: [Int: Data] = [:]

    public init() {}

    /// Marks `slot` only if it still holds the bytes that failed to load.
    @discardableResult
    public mutating func markFailedLoad(slot: Int, loadedContent: Data, currentContent: Data?) -> Bool {
        guard currentContent == loadedContent else { return false }
        content[slot] = loadedContent
        return true
    }

    public mutating func clear(slot: Int) {
        content[slot] = nil
    }

    public func isMarked(slot: Int) -> Bool {
        content[slot] != nil
    }

    /// True when `slot` is marked and `currentContent` is the marked identity key.
    public func matches(slot: Int, currentContent: Data?) -> Bool {
        guard let marked = content[slot] else { return false }
        return marked == currentContent
    }

    /// Overlays the marks on the statuses read from disk (index i is slot
    /// i + 1): an occupied slot whose file still has its marked identity key becomes
    /// `.corrupted`, otherwise the disk status stands and the mark is dropped.
    /// The mark also ends when the slot's content changes or cannot be read,
    /// which is the safe direction. `currentContent` is called only for marked
    /// occupied slots.
    public mutating func apply(
        to statuses: [SaveSlotStatus], currentContent: (Int) -> Data?
    ) -> [SaveSlotStatus] {
        var result = statuses
        for index in result.indices {
            let slot = index + 1
            guard isMarked(slot: slot) else { continue }
            if case .occupied = result[index], matches(slot: slot, currentContent: currentContent(slot)) {
                result[index] = .corrupted
            } else {
                clear(slot: slot)
            }
        }
        return result
    }
}

/// Request bookkeeping for loading and saving a run, owned by the main-actor
/// game model. Pure value type so the rules are reachable from `swift test`:
/// GamePresentation hosts it for that reason only, not because it is HUD logic.
///
/// Requests carry ids, not booleans: worker callbacks hop to the main actor
/// in no guaranteed order, and a stale callback must be told apart from the
/// current one. These ids are separate from the worker's `runStartsEnqueued`
/// counter (run-start ordering); the two never mix.
public struct RunRequestGate: Equatable, Sendable {
    /// The single status line shown on the title screen and the pause menu.
    public private(set) var statusError: String?
    /// Id of the load in flight, if any. At most one.
    public private(set) var pendingLoad: UInt64?
    /// Id of the Save & Quit request whose success may return to the title.
    public private(set) var pendingSaveQuit: UInt64?
    /// Last id handed out; ids start at 1 and wrap with `&+=`.
    private var lastIssued: UInt64 = 0

    public init() {}

    public var isLoadPending: Bool { pendingLoad != nil }

    /// Starts a load. Returns nil while another load is pending; otherwise a
    /// new id, and the status error is cleared.
    public mutating func beginLoad() -> UInt64? {
        guard pendingLoad == nil else { return nil }
        let id = nextId()
        pendingLoad = id
        statusError = nil
        return id
    }

    /// The load `id` succeeded. False (and no change) when `id` is not the
    /// pending load.
    public mutating func completeLoad(_ id: UInt64) -> Bool {
        guard pendingLoad == id else { return false }
        pendingLoad = nil
        statusError = nil
        return true
    }

    /// The load `id` failed. False (and no change) when `id` is not the
    /// pending load.
    public mutating func failLoad(_ id: UInt64, message: String) -> Bool {
        guard pendingLoad == id else { return false }
        pendingLoad = nil
        statusError = message
        return true
    }

    /// Starts a save. Returns nil only for a second Save & Quit while one is
    /// pending; otherwise a new id and the status error is cleared. A Save &
    /// Quit request becomes the one whose success may quit.
    public mutating func beginSave(quitOnSuccess: Bool) -> UInt64? {
        guard !(quitOnSuccess && pendingSaveQuit != nil) else { return nil }
        let id = nextId()
        statusError = nil
        if quitOnSuccess { pendingSaveQuit = id }
        return id
    }

    /// The save `id` succeeded. Returns true iff the caller should quit to the
    /// title (`id` is the pending Save & Quit, which is then cleared). Clears
    /// the status error only when `id` is the newest request.
    public mutating func completeSave(_ id: UInt64) -> Bool {
        let quit = pendingSaveQuit == id
        if quit { pendingSaveQuit = nil }
        if id == lastIssued { statusError = nil }
        return quit
    }

    /// The save `id` failed: always report it; a failed Save & Quit no longer
    /// quits.
    public mutating func failSave(_ id: UInt64, message: String) {
        statusError = message
        if pendingSaveQuit == id { pendingSaveQuit = nil }
    }

    /// Starts a new run (new, daily, restart). False and no change while a
    /// load is pending; otherwise clears the status error and any pending
    /// Save & Quit.
    public mutating func beginRunStart() -> Bool {
        guard pendingLoad == nil else { return false }
        statusError = nil
        pendingSaveQuit = nil
        return true
    }

    /// Forgets the pending Save & Quit (a screen change makes its success stale).
    public mutating func cancelSaveQuit() {
        pendingSaveQuit = nil
    }

    public mutating func setError(_ message: String) {
        statusError = message
    }

    /// Drops the status line without starting a request (a picker opening fresh).
    public mutating func clearStatusError() {
        statusError = nil
    }

    /// Play time of a run (`CaveRun.playTimeTicks`, wrapping).
    public static func playTimeTicks(tick: UInt64, runStartTick: UInt64) -> UInt64 {
        CaveRun.playTimeTicks(tick: tick, runStartTick: runStartTick)
    }

    private mutating func nextId() -> UInt64 {
        lastIssued &+= 1
        return lastIssued
    }
}

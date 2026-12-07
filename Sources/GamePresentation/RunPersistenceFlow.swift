import Foundation
import SimulationCore

/// Why a save request was refused before anything was written. The messages
/// are ASCII so they render in `BitmapFont` as they are.
public enum RunSaveRefusal: Error, LocalizedError, Equatable, Sendable {
    case hardcore
    case sanctuary
    case noActiveRun

    public var errorDescription: String? {
        switch self {
        case .hardcore: return "Hardcore runs cannot be saved"
        case .sanctuary: return "Cannot save inside a sanctuary"
        case .noActiveRun: return "No run to save"
        }
    }
}

/// Builds the save state of a live run. Pure: reads the run and the wand
/// controller, writes nothing.
public enum RunSavePreparation {
    /// Builds per-wand runtime states and calls `run.makeSaveState`.
    /// A hardcore run (`makeSaveState` returns nil) throws `.hardcore`;
    /// `SaveError.sanctuaryActive` becomes `.sanctuary`. Other errors pass through.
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
        do {
            guard let state = try run.makeSaveState(wandRuntime: runtimeStates) else {
                throw RunSaveRefusal.hardcore
            }
            return state
        } catch SaveError.sanctuaryActive {
            throw RunSaveRefusal.sanctuary
        }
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

    /// Play time of a run: ticks since the run started, floored at 0.
    public static func playTimeTicks(tick: UInt64, runStartTick: UInt64) -> UInt64 {
        tick >= runStartTick ? tick - runStartTick : 0
    }

    private mutating func nextId() -> UInt64 {
        lastIssued &+= 1
        return lastIssued
    }
}

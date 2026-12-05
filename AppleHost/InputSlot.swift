import Foundation
import GamePresentation
import SimulationCore
import os

/// Thread-safe slot for passing the latest input state from the main thread
/// to the simulation worker. The main thread writes; the worker reads the
/// latest value each tick. Uses `os_unfair_lock` for minimal overhead.
final class InputSlot: @unchecked Sendable {
    private var payload: InputPayload
    private let lock = OSAllocatedUnfairLock()

    /// Tick-indexed FIFO command queue for world-mutating actions. Main thread
    /// enqueues with a target tick; worker drains only commands due at that
    /// tick before `advance`. Uses `os_unfair_lock` for minimal overhead.
    private var commands = TickCommandQueue<SimulationCommand>()
    private let commandLock = OSAllocatedUnfairLock()

    init() {
        self.payload = InputPayload()
    }

    /// Writes a new input payload (main thread). Edges the worker has not
    /// consumed yet (jump press, cast press) carry over into the new payload,
    /// so a press is not lost when two frames are written before one tick.
    func write(_ newPayload: InputPayload) {
        lock.lock()
        var merged = newPayload
        if payload.controls.jump && !merged.controls.jump {
            merged.controls = GameplayInputResult(
                horizontal: merged.controls.horizontal,
                jump: true,
                heldJump: merged.controls.heldJump
            )
        }
        if payload.heldInput.castPressed {
            merged.heldInput.latchCastPress()
        }
        payload = merged
        lock.unlock()
    }

    /// Reads the latest input payload (worker thread).
    func read() -> InputPayload {
        lock.lock()
        let value = payload
        lock.unlock()
        return value
    }

    /// Returns the latest payload as written and, in the same lock, clears its
    /// one-shot state (jump and cast press edges, one-shot commands) so
    /// catch-up ticks do not repeat them. Held state is kept.
    func consumeTransient() -> InputPayload {
        lock.lock()
        let written = payload
        var value = payload
        // Clear one-shot edges, keep held state
        value.heldInput.clearCastPress()
        value.controls = GameplayInputResult(
            horizontal: value.controls.horizontal,
            jump: false,
            heldJump: value.controls.heldJump
        )
        value.paintCommands.removeAll(keepingCapacity: true)
        value.fluidActions.removeAll(keepingCapacity: true)
        value.wandSlotDelta = 0
        value.craftingActions.removeAll(keepingCapacity: true)
        value.runControl = nil
        // Persist the cleared payload so catch-up ticks don't re-apply one-shots
        payload = value
        lock.unlock()
        return written
    }

    /// Enqueues a world-mutating command with a target tick (main thread).
    /// The command is applied by the worker when its tick reaches `targetTick`.
    func enqueueCommand(_ command: SimulationCommand, targetTick: UInt64) {
        commandLock.lock()
        commands.enqueue(command, targetTick: targetTick)
        commandLock.unlock()
    }

    /// Drains commands whose `targetTick <= upToTick` in FIFO order
    /// (worker thread).
    func drainCommands(upToTick: UInt64) -> [SimulationCommand] {
        commandLock.lock()
        let drained = commands.drain(upToTick: upToTick)
        commandLock.unlock()
        return drained
    }
}

/// All input state needed by the worker for simulation ticks.
/// Main thread accumulates input and writes the complete payload each frame.
struct InputPayload: @unchecked Sendable {
    /// Aggregated keyboard/touch controls for this tick.
    var controls: GameplayInputResult = GameplayInputResult(horizontal: 0, jump: false, heldJump: false)

    /// Held paint/cast state (continuous actions).
    var heldInput: HeldInput = HeldInput()

    /// Current cast aim cell.
    var castAim: CellPosition? = nil

    /// Current selected material for painting.
    var selectedMaterial: Material = .sand

    /// One-shot paint commands collected since last tick.
    var paintCommands: [(CellPosition, Material)] = []

    /// Fluid actions collected since last tick.
    var fluidActions: [FluidAction] = []

    /// Wand slot delta (cycle active slot).
    var wandSlotDelta: Int = 0

    /// Crafting actions collected since last tick.
    var craftingActions: [CraftingAction] = []

    /// Run control request (rare; processed synchronously by worker).
    var runControl: RunControlRequest? = nil
}

/// Fluid action types for one-shot flask operations.
enum FluidAction: Sendable, Equatable {
    case collect(at: CellPosition)
    case pour(at: CellPosition)
    case throwFlask(at: CellPosition)
}

/// Crafting action types.
enum CraftingAction: Sendable, Equatable {
    case tryCraft
    case placeInGrid(index: Int, material: Material)
    case clearGridSlot(index: Int)
    case toggleGrid
}

/// Run control requests (restart, new run, level transition, save/load, etc.).
enum RunControlRequest: Sendable, Equatable {
    case restart(newSeed: Bool)
    case newRun(seed: UInt64?, modifiers: RunModifiers)
    case nextLevel
    case exitSanctuary
    case purchaseSanctuaryOffer(offerId: String)
    /// Save the current run to slot `slot` (1...3).
    case saveRun(slot: Int)
    /// Load the run from slot `slot` using the provided save bytes.
    case loadRun(slot: Int, bytes: [UInt8])
}

/// World-mutating commands sent from the main thread to the simulation worker.
/// Drained FIFO at each tick boundary before `advance`. Commands enqueued
/// before tick N's `advance` apply to tick N.
enum SimulationCommand: Sendable, Equatable {
    /// Paint one cell at `cell` with `material`.
    case paint(at: CellPosition, material: Material)
    /// One-shot fluid action.
    case fluidAction(FluidAction)
    /// Cycle active wand slot by `delta` (+1 or -1).
    case cycleWandSlot(Int)
    /// Set cast aim to `cell`.
    case castAim(CellPosition?)
    /// Set whether the cast button is held.
    case setCastHeld(Bool)
    /// Cycle wand material by `direction` (+1 or -1).
    case cycleWandMaterial(Int)
    /// Restart the current run (optionally with a new seed).
    case restart(newSeed: Bool)
    /// Start a completely new run, optionally with an explicit seed and modifiers.
    case newRun(seed: UInt64?, modifiers: RunModifiers)
    /// Advance to the next level.
    case nextLevel
    /// Exit the sanctuary.
    case exitSanctuary
    /// Purchase a sanctuary shop offer.
    case purchaseSanctuaryOffer(offerId: String)
    /// Reset the simulation clock / telemetry baseline.
    case resetClock
    /// Try to craft a spell from the crafting grid.
    case tryCraft
    /// Place material in crafting grid slot.
    case placeInGrid(index: Int, material: Material)
    /// Clear crafting grid slot.
    case clearGridSlot(index: Int)
    /// Toggle crafting grid visibility (for UI sync).
    case toggleGrid
    /// Commit wand edit buffer to authoritative wand (carries the buffer).
    case commitWandEdit(buffer: [Spell?])
    /// Discard uncommitted wand edits (restores pre-edit wand on worker).
    case discardWandEdit(preEditWand: Wand)
    /// Save the current run to slot `slot` (1...3).
    case saveRun(slot: Int)
    /// Load the run from slot `slot` using the provided save bytes.
    case loadRun(slot: Int, bytes: [UInt8])
}

/// Helper for consuming tick-based input on the main thread.
/// Mirrors GameplayInput.consumeTick() but without consuming pendingJump
/// (which is consumed once per tick on the main thread).
struct TickInput {
    var horizontal: Int = 0
    var jump: Bool = false
    var heldJump: Bool = false
}

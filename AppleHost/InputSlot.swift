import Foundation
import GamePresentation
import SandboxScenarios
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
    /// consumed yet (jump, paint and cast presses) carry over into the new
    /// payload, so a press is not lost when two frames are written before one
    /// tick.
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
        if payload.heldInput.paintPressed && !merged.heldInput.paintPressed {
            merged.heldInput.latchPaintPress(cell: payload.heldInput.paintPressCell)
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
    /// edges (jump, paint and cast presses) so catch-up ticks do not repeat
    /// them. Held state is kept.
    func consumeTransient() -> InputPayload {
        lock.lock()
        let written = payload
        var value = payload
        // Clear one-shot edges, keep held state
        value.heldInput.clearCastPress()
        value.heldInput.clearPaintPress()
        value.controls = GameplayInputResult(
            horizontal: value.controls.horizontal,
            jump: false,
            heldJump: value.controls.heldJump
        )
        // Persist the cleared payload so catch-up ticks don't repeat the edges
        payload = value
        lock.unlock()
        return written
    }

    /// Drops an unconsumed paint press, so a click made before a pause or a
    /// run start does not blast afterwards.
    func clearPaintPress() {
        lock.lock()
        payload.heldInput.clearPaintPress()
        lock.unlock()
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

    /// Whether the brush draws explosions instead of `selectedMaterial`.
    var explosionBrushSelected = false
}

/// Fluid action types for one-shot flask operations.
enum FluidAction: Sendable, Equatable {
    case collect(at: CellPosition)
    case pour(at: CellPosition)
    case throwFlask(at: CellPosition)
}

/// World-mutating commands sent from the main thread to the simulation worker.
/// Drained FIFO at each tick boundary before `advance`. Commands enqueued
/// before tick N's `advance` apply to tick N.
enum SimulationCommand: Sendable, Equatable {
    /// Paint one cell at `cell` with `material`.
    case paint(at: CellPosition, material: Material)
    /// Paint the brush stroke from `from` to `to`, both ends included.
    case paintStroke(from: CellPosition, to: CellPosition, radius: Int, material: Material)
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
    /// Start a new run in the streamed world, optionally with an explicit seed.
    case newStreamedRun(seed: UInt64?, start: StreamedRun.Start)
    /// Advance to the next level.
    case nextLevel
    /// Exit the sanctuary.
    case exitSanctuary
    /// Purchase a sanctuary shop offer.
    case purchaseSanctuaryOffer(offerId: String)
    /// Assemble the active wand from three carried parts in the sanctuary
    /// (`CaveRun.assembleWand`); a refusal changes nothing.
    case assembleWand(coreId: String, gripId: String, emitterId: String)
    /// Carry the headless wand parts. Headless tooling only
    /// (`GameModel.grantHeadlessWandParts`): no key, tag or UI path sends it.
    case grantWandParts
    /// Add gold to a run in the sanctuary. Headless tooling only
    /// (`GameModel.grantHeadlessGold`): no key, tag or UI path sends it.
    case grantGold(Int)
    /// Clear the way under the character down to the exit band of the run
    /// `runGeneration`. Headless tooling only: `GameModel.digToExit()` (macOS)
    /// is its one sender. Not behind `#if os(macOS)`, like `.grantGold`; no iOS
    /// sender. The worker clears the window under the character each tick until
    /// the run leaves the playing state, latches the exit, or is replaced.
    case clearExitShaft(runGeneration: UInt64)
    /// Reset the simulation clock / telemetry baseline.
    case resetClock
    /// Put a crafted spell in the wand. `request` is echoed to the worker's
    /// `onCraftSettled`.
    case tryCraft(spell: Spell, request: UInt64)
    /// Place material in crafting grid slot.
    case placeInGrid(index: Int, material: Material)
    /// Clear crafting grid slot.
    case clearGridSlot(index: Int)
    /// Toggle crafting grid visibility (for UI sync).
    case toggleGrid
    /// Commit the wand edit buffer (held by `GameModel`). In a `CaveRun` the
    /// run owns the wand: the buffer is committed to its active wand, which
    /// refuses an empty wand list or a slot-count mismatch, and the worker
    /// mirrors the slots and selected slot into its `WandController` only if the
    /// run applied it.
    /// In a streamed run the buffer replaces the worker's `WandController`
    /// slots when the slot counts match; otherwise it is dropped.
    case commitWandEdit(buffer: [Spell?])
    /// Discard uncommitted wand edits. In a `CaveRun` the payload is ignored:
    /// the buffer never reached the run, so the worker re-aligns its
    /// `WandController` slots and selected slot with the run's active wand.
    /// In a streamed run the worker restores its `WandController` wand from
    /// `preEditWand`.
    case discardWandEdit(preEditWand: Wand)
    /// Save the current run to slot `slot` (1...3). `request` is echoed to the
    /// worker's save callbacks.
    case saveRun(slot: Int, request: UInt64)
    /// Load the run from slot `slot` using the provided save bytes. `request`
    /// is echoed to the worker's load callbacks. `runIdentity` is the slot
    /// sidecar's run identity, which a loaded Cave Run keeps for its saves;
    /// a streamed run ignores it.
    case loadRun(slot: Int, bytes: [UInt8], runIdentity: UUID?, request: UInt64)
    /// Start (or restart) scripted playback of `scenario` from tick 0. A run
    /// start: enqueue with `enqueueRunStart`. Discards the current cave run.
    case startSandbox(SandboxScenario)
    /// End scenario playback: drops the runner and any failure and publishes
    /// `.empty`; a no-op when no scenario is installed. Not a run start.
    case endSandbox
}

/// Helper for consuming tick-based input on the main thread.
/// Mirrors GameplayInput.consumeTick() but without consuming pendingJump
/// (which is consumed once per tick on the main thread).
struct TickInput {
    var horizontal: Int = 0
    var jump: Bool = false
    var heldJump: Bool = false
}

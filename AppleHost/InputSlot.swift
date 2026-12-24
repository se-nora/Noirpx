import Foundation
import GamePersistence
import GamePresentation
import InputAdapters
import SandboxScenarios
import SimulationCore
import os

/// Thread-safe slot for passing the latest input state from the main thread
/// to the simulation worker. The main thread writes an `InputSnapshot`; the
/// worker consumes the latest value each tick. Uses `os_unfair_lock` for
/// minimal overhead.
///
/// The `SimulationCommand` queue is authoritative for paint clicks and
/// strokes, fluid, wand-slot, crafting and run-control one-shots. The worker
/// reads only the snapshot's held fields and its press edges (`jump`,
/// `paintPressed`, `paintPressCell`, `castPressed`). The slot merges
/// `paintClicks`, `paintStrokes`, `fluidActions`, `craftingActions`,
/// `wandSlotDelta` and `runControl` so they survive frames written between
/// two ticks, but the worker does not read them and no caller fills them.
final class InputSlot: @unchecked Sendable {
    private var snapshot: InputSnapshot = .empty
    private let lock = OSAllocatedUnfairLock()

    /// Tick-indexed FIFO command queue for world-mutating actions. Main thread
    /// enqueues with a target tick; worker drains only commands due at that
    /// tick before `advance`. Uses `os_unfair_lock` for minimal overhead.
    private var commands = TickCommandQueue<SimulationCommand>()
    private let commandLock = OSAllocatedUnfairLock()

    /// Writes a new input snapshot (main thread). One-shots the worker has not
    /// consumed yet carry over into the new snapshot, so a press is not lost
    /// when two frames are written before one tick; held fields come from the
    /// new snapshot.
    func write(_ newSnapshot: InputSnapshot) {
        lock.lock()
        snapshot = Self.merging(pending: snapshot, into: newSnapshot)
        lock.unlock()
    }

    /// Reads the latest input snapshot without consuming it.
    func read() -> InputSnapshot {
        lock.lock()
        let value = snapshot
        lock.unlock()
        return value
    }

    /// Returns the latest snapshot as written and, in the same lock, clears
    /// its one-shots so catch-up ticks do not repeat them. Held fields are
    /// kept.
    func consumeTransient() -> InputSnapshot {
        lock.lock()
        let written = snapshot
        snapshot.clearOneShots()
        lock.unlock()
        return written
    }

    /// Drops an unconsumed paint press, so a click made before a pause or a
    /// run start does not blast afterwards.
    func clearPaintPress() {
        lock.lock()
        snapshot.paintPressed = false
        snapshot.paintPressCell = nil
        lock.unlock()
    }

    /// `pending` is the stored, unconsumed snapshot; `new` is the frame just
    /// written. Held fields come from `new`. Edges OR together, except that a
    /// newer paint press keeps its own cell. One-shot arrays keep the older
    /// entries first, wand-slot steps add up (clamped to `Int8`), and a newer
    /// run-control request replaces an older one.
    private static func merging(pending old: InputSnapshot, into new: InputSnapshot) -> InputSnapshot {
        var merged = new
        merged.jump = old.jump || new.jump
        merged.castPressed = old.castPressed || new.castPressed
        if old.paintPressed && !new.paintPressed {
            merged.paintPressed = true
            merged.paintPressCell = old.paintPressCell
        }
        merged.paintClicks = carried(old.paintClicks, before: new.paintClicks)
        merged.paintStrokes = carried(old.paintStrokes, before: new.paintStrokes)
        merged.fluidActions = carried(old.fluidActions, before: new.fluidActions)
        merged.craftingActions = carried(old.craftingActions, before: new.craftingActions)
        merged.wandSlotDelta = Int8(clamping: Int(old.wandSlotDelta) + Int(new.wandSlotDelta))
        merged.runControl = new.runControl ?? old.runControl
        return merged
    }

    /// `old` followed by `new`; allocates only when both are non-empty.
    private static func carried<Element>(_ old: [Element], before new: [Element]) -> [Element] {
        old.isEmpty ? new : (new.isEmpty ? old : old + new)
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

// Legacy bridge: remove in remove-inputpayload-shim.
/// One tick's input in the legacy shape. `GameModel` no longer builds one: it
/// writes its `InputAdapter`'s snapshot to `SimulationWorker.writeInput`, and
/// the worker builds its `HeldInput` with `HeldInput(snapshot:)`.
/// `payload.snapshot` documents the snapshot `ShimInputAdapter.tick` reports
/// for the same state, and `init(snapshot:)` backs the bridge tests in
/// `InputSlotTests`. Both stay for the shim equivalence and legacy tests
/// until `remove-inputpayload-shim`.
struct InputPayload: Equatable, @unchecked Sendable {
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

// Legacy bridge: remove in remove-inputpayload-shim.
extension InputPayload {
    /// `input` in the legacy shape. It drops what that shape cannot hold:
    /// `paintClicks`, `paintStrokes`, `fluidActions`, `craftingActions`,
    /// `wandSlotDelta` and `runControl` (the command queue carries those);
    /// `heldInput` comes from `HeldInput(snapshot:)`.
    init(snapshot input: InputSnapshot) {
        self.init(
            controls: GameplayInputResult(horizontal: Int(input.horizontal), jump: input.jump,
                                          heldJump: input.heldJump),
            heldInput: HeldInput(snapshot: input),
            castAim: input.castAim,
            selectedMaterial: input.selectedMaterial,
            explosionBrushSelected: input.explosionBrushSelected
        )
    }

    /// This payload as a snapshot, the way `ShimInputAdapter.tick` reports
    /// the same state; clears nothing. The `InputSnapshot` initializer clamps
    /// `controls.horizontal` to -1...1, so a payload outside that range does
    /// not round-trip (the core clamps movement the same way).
    var snapshot: InputSnapshot {
        InputSnapshot(
            horizontal: Int8(clamping: controls.horizontal),
            heldJump: controls.heldJump,
            paintHeld: heldInput.paintHeld,
            paintCell: heldInput.paintCell,
            castHeld: heldInput.castHeld,
            castAim: castAim,
            brushRadius: UInt8(clamping: heldInput.brushRadius),
            selectedMaterial: selectedMaterial,
            explosionBrushSelected: explosionBrushSelected,
            jump: controls.jump,
            paintPressed: heldInput.paintPressed,
            paintPressCell: heldInput.paintPressCell,
            castPressed: heldInput.castPressed
        )
    }
}

// Legacy bridge: remove in remove-inputpayload-shim.
extension HeldInput {
    /// The held paint and cast state of `input`, as the worker reads it each
    /// tick. It drops `paintCell` when `paintHeld` is false and
    /// `paintPressCell` when `paintPressed` is false, and `setBrushRadius`
    /// clamps a `brushRadius` outside 1...`BrushShape.maxRadius`.
    init(snapshot input: InputSnapshot) {
        self.init()
        setBrushRadius(Int(input.brushRadius))
        // Both setters latch a press; the explicit edge below decides it.
        if input.paintHeld { setPaintHeld(true, cell: input.paintCell) }
        if input.paintPressed {
            latchPaintPress(cell: input.paintPressCell)
        } else {
            clearPaintPress()
        }
        if input.castHeld { setCastHeld(true) }
        if input.castPressed { latchCastPress() } else { clearCastPress() }
    }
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
    /// Take the free perk of the sanctuary choice (`CaveRun.takeSanctuaryPerk`);
    /// a refusal changes nothing.
    case takeSanctuaryPerk(PerkType)
    /// Reroll the unsold sanctuary shop offers once per visit for gold
    /// (`CaveRun.rerollSanctuaryShop`); a refusal changes nothing.
    case rerollSanctuaryShop
    /// Assemble the active wand from three carried parts in the sanctuary
    /// (`CaveRun.assembleWand`); a refusal changes nothing.
    case assembleWand(coreId: String, gripId: String, emitterId: String)
    /// Carry the headless wand parts. Headless tooling only
    /// (`GameModel.grantHeadlessWandParts`): no key, tag or UI path sends it.
    case grantWandParts
    /// Add gold to a run in the sanctuary. Headless tooling only
    /// (`GameModel.grantHeadlessGold`): no key, tag or UI path sends it.
    case grantGold(Int)
    /// Start a new run on the boss level with the character in the arena.
    /// Headless tooling only (`GameModel.startHeadlessBossArena`): no key, tag,
    /// launch setting or UI path sends it.
    case startBossArena(seed: UInt64)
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
    /// a streamed run ignores it. A test driver: no production code sends it.
    case loadRun(slot: Int, bytes: [UInt8], runIdentity: UUID?, request: UInt64)
    /// Load the run from the slot of `payload`, which the host opened and
    /// validated on the main thread; the worker reads its bytes, then loads
    /// them as `.loadRun` does. The run identity is
    /// `payload.metadata.runIdentity`. `request` is echoed to the worker's
    /// load callbacks; a failed read reports to `onLoadFailed` and leaves the
    /// run as it was.
    case loadRunFromSlot(payload: SlotPayload, request: UInt64)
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

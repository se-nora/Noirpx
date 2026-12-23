---
id: input-controls
title: Input and controls system
status: inprogress
priority: 44
complexity: 4
track: noita
depends: [input-adapters-module, input-snapshot-contract, keyboard-mouse-adapter, touch-adapter, gamepad-adapter-stub, binding-store, replay-recorder, replay-player, input-slot-migration, simulation-worker-input, caverun-advance-signature, gamemodel-adapter, deprecate-gameplayinput, manual-verification, integration-tests]
blocked-by: []
areas: [platform, input]
runner: claude
group: input-controls-core
---

## Why

PLAN.md pillar 3 lists "input/controls (stub only)" as incomplete. The simulation needs a clean, platform-agnostic input contract: a fixed-tick input snapshot (InputSnapshot) that the simulation consumes deterministically. Currently there is no input abstraction; platform input (macOS/iOS) feeds directly into game logic without a stable interface.

## Scope

**Phase 1: Contract & Shim (unblocks parallel adapter work)**
- Create `InputAdapters` SwiftPM module with `InputSnapshot`, `InputAdapter` protocol, `InputAction`
- Define `InputSnapshot` as a single `Sendable`, `Equatable`, `Codable` value type containing all input for one tick
- Implement `ShimInputAdapter` wrapping current `GameplayInput` + `HeldInput` → `InputSnapshot` so existing code works
- Create `BindingStore`: unified JSON at `ApplicationSupport/Noirpx/bindings.json` with platform-specific sections
- Migrate `InputSlot` from `InputPayload` to `InputSnapshot`
- Change `CaveRun.advance` signature to take `InputSnapshot` (unpack inside)
- Update `SimulationWorker` to read `InputSnapshot` and pass to `CaveRun.advance` (must follow signature change)

**Phase 2: Real Adapters & Bindings (run in parallel after Phase 1)**
- `KeyboardMouseAdapter`: macOS NSEvent → `InputSnapshot` (no GameModel callbacks)
- `TouchAdapter`: iOS UITouch → `InputSnapshot` (raw zone mapping only; visual controls separate)
- `GamepadAdapter` stub: compiles, returns empty snapshot, exposes deadZone
- `ReplayRecorder`: JSON Lines record/playback with header + one snapshot per tick

**Phase 3: Replay Player, Integration & Cleanup (serial after Phase 2)**
- `ReplayPlayer`: implements `InputAdapter`, reads snapshots from file
- `GameModel` switches from shim to real adapters via factory
- Deprecate `GameplayInput`, `GameplayInputResult`, `HeldInput`, `InputPayload`, `ShimInputAdapter`

Out of scope: on-screen touch UI layout (separate `touch-controls-ui` goal), haptics, input settings UI, accessibility remapping, binary replay format.

## Acceptance

- `InputSnapshot` produced each tick from platform adapters; simulation reads only this type
- Keyboard, gamepad, and touch produce identical logical actions for same player intent
- Input recording/replay yields bit-identical simulation given same seed
- No platform types (NSEvent, UITouch, GCController) in SimulationCore or InputAdapters
- Configurable bindings load from unified `bindings.json` at `ApplicationSupport/Noirpx/`
- macOS app plays Cave Run with keyboard/mouse via `InputSnapshot`
- iOS Simulator app plays Cave Run with touch via `InputSnapshot`
- Replay: record 10s session → playback yields bit-identical snapshot digests (same seed)
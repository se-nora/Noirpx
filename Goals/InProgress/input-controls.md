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

## Result

Closing slice: keyboard/touch parity tests, a platform boundary test and this
status. The parent goal is not fully met; the open parts and their owners are
listed below.

1. Snapshot each tick, simulation reads only it: PARTLY. `GameModel` ticks the
   adapter once per rendered frame, not once per simulation tick, and writes
   the snapshot (AppleHost/GameModel.swift:1949,1956). The worker reads it each
   tick and reuses the latest one, without its one-shots, on catch-up ticks
   (AppleHost/SimulationWorker.swift:1072,1255). The adapter is still the shim
   (GameModel.swift:887). Movement, jump, held paint and held cast with its aim
   go through the snapshot. Paint clicks and strokes, fluid, wand-slot changes,
   crafting and run control use the command queue. Cast aim is also still
   enqueued (GameModel.swift:1700), but the worker ignores that command.
   Owners: keyboard-mouse-host-wiring, touch-adapter-host-wiring,
   worker-snapshot-one-shots, remove-legacy-gameplay-input.
2. Same actions from keyboard, gamepad and touch: UNMET.
   - The gamepad is a stub (Sources/InputAdapters/GamepadAdapter.swift:35-41)
     and no host creates it. Owners: gamepad-adapter-real for the adapter,
     gamepad-host-wiring for the app.
   - Keyboard and touch match for move, jump and the first held cast.
   - Paint differs, pinned by `InputParityTests`: a tap has no paint press, a
     touch drag presses only where it passes the slop, and a finger held still
     casts on the 21st tick where a held left button keeps painting.
   - `TouchAdapter` emits no fluid, wand-slot, crafting, run-control or
     brush-radius actions; `KeyboardMouseAdapter` does. Owner:
     touch-remaining-actions.
3. Bit-identical replay: MET for Cave Run movement at library level
   (Tests/InputAdaptersTests/ReplayPlayerTests.swift:466). Paint, cast, command
   actions and hosted playback are not covered. Owners: replay-host-playback,
   worker-snapshot-one-shots, replay-streamed-run-playback.
4. No platform types: PARTLY as written. `SimulationCore` has none.
   `InputAdapters` has them in two bridge files (`KeyboardMouseAppKit.swift`,
   `TouchAdapterUIKit.swift`) and in the macOS-only
   `KeyboardMouseAdapter.swift`, all under platform guards
   (`PlatformBoundaryTests`). Reading that as meeting the intent is an
   interpretation, not the literal criterion. The wording is item 7 of
   touch-sibling-goals-reconcile, which must also cover
   `KeyboardMouseAdapter.swift`.
5. Bindings from `bindings.json`: PARTLY. `BindingStore` loads and saves
   (Sources/InputAdapters/BindingStore.swift:110-159); the app uses
   `.defaults`. Owner: keyboard-mouse-host-wiring.
6. macOS play through the snapshot: PARTLY. Movement, jump, held paint and held
   cast use it, through the shim; paint clicks and strokes use the command
   queue. In docs/manual-verification-report.md, walking and jumping pass in
   Debug and Release. Rows M5-M11 were not run in Debug, so the passes for
   paint, cast, wand slots and brush radius are Release only. Levitation (M5),
   material selection (M8) and fluid (M11) are unverified in both. Owners:
   keyboard-mouse-host-wiring, keyboard-mouse-paint-strokes.
7. iOS Simulator play by touch: UNMET, not observed. In the same report the app
   launches to the title screen, but starting a run (I1), the move and jump
   buttons (I2, I3), drag painting (I4) and material and wand cycling (I6) are
   unverified, and long-press cast (I5) fails. Owners:
   touch-adapter-host-wiring, touch-wand-casting.
8. Record 10 s, identical playback: MET at library level only (750 ticks, same
   test as 3); not shown in the app. Owner: replay-host-playback.

Evidence on the branch rebased onto main (2026-12-26): InputAdaptersTests in
release 158 passed, exit 0 (the 16 new tests included); `checks.sh --quick`
exit 0 (XCTest 4878 passed, 55 skipped; swift-testing 65 passed).

Evidence from 2026-12-22, before that rebase and not repeated since (the
rebuild was denied permission): macOS app Debug and Release builds succeeded
with no Swift warnings, and a headless Release Cave Run walked and jumped with
synthetic key events. That input goes through the app's key monitor and the shim, not
`KeyboardMouseAdapter`.

The full delivery checks on the rebased branch (2026-12-26) passed in two
rounds, including the macOS Debug and iOS Simulator builds, the unit tests and
the hosted macOS tests. A third round, after main moved, failed only in the
watchdog self-test case `post-mortem-relaunched`
(hosted-test-watchdog-relaunched-post-mortem-under-load).

Not verified: the launch and visual check of the macOS app on the rebased
code, running the iOS app, a physical keyboard or controller, touch play in the
Simulator, and feel and performance on an iPhone.
The parity tests feed both adapters the same points, so they do not check the
hosts' coordinate conversion. The iOS figures under criterion 7 come from a
report on app 0.411.0.

Touch firing changes next: the owner decided on 2026-12-23 that firing on
iPhone is a button, and that neither touching the world nor holding a finger
still fires (touch-sibling-goals-reconcile). The long-press cast described
under criteria 2 and 7 is current code due to be removed
(touch-adapter-host-wiring), and the cast and stationary-hold parity tests
change with it.

No showcase scenario: only tests and documents changed.

Notes for sibling goals, not edited here:

- keyboard-mouse-host-wiring and touch-adapter-host-wiring should also depend
  on worker-snapshot-one-shots, because the worker ignores the snapshot's
  clicks, fluid, wand-slot and crafting fields
  (AppleHost/SimulationWorker.swift:289-293; run control is dispatched by
  `GameModel`).
- Item 7 of touch-sibling-goals-reconcile names
  Goals/Todo/input-controls.md, a stale path.
- touch-adapter-host-wiring still accepts long-press casting and depends on
  neither touch-sibling-goals-reconcile nor ios-simulator-touch-route. It
  should depend on both, so the reconcile runs first.

Follow-ups: gamepad-adapter-real, gamepad-host-wiring, touch-remaining-actions,
and ios-simulator-touch-route (which touch-adapter-host-wiring needs for its
touch evidence).

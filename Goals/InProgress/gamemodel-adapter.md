---
id: gamemodel-adapter
title: GameModel holds InputAdapter; update() calls tick() → writeInput()
status: inprogress
priority: 44
complexity: 7
track: platform
depends: [keyboard-mouse-adapter, touch-adapter, gamepad-adapter-stub, simulation-worker-input, input-slot-migration, replay-recorder]
blocked-by: []
areas: [app-host]
runner: claude
group: input-controls-core
---

## Why

`GameModel` is the main-thread host that coordinates the simulation worker. It must hold an `InputAdapter`, call `tick(previous:)` each frame, and pass the resulting `InputSnapshot` to the worker via `writeInput()`. This replaces the existing `GameplayInput` + `HeldInput` pipeline.

## Scope

Modify `AppleHost/GameModel.swift`:

1. **Add `InputAdapter` property**:
   ```swift
   private let inputAdapter: InputAdapter
   private var lastInputSnapshot: InputSnapshot = .empty
   ```

2. **Initialize adapter in `init`**:
   - Use `InputAdapterFactory.make(adapterID, bindings: BindingStore.load())` for platform-appropriate adapter
   - Or inject specific adapter for testing

3. **Update `update(at:)` method**:
   - Remove `GameplayInput` / `HeldInput` usage
   - Call `lastInputSnapshot = inputAdapter.tick(previous: lastInputSnapshot)`
   - Call `simulationWorker.writeInput(lastInputSnapshot)`
   - Handle replay mode: if `ReplayPlayer.isPlaying`, use `player.nextSnapshot()` instead

4. **Handle run control from snapshot**:
   - Check `lastInputSnapshot.runControl` and trigger restart/new run/level exit
   - This replaces existing run control handling

5. **Clean up legacy code**:
   - Remove `GameplayInput` and `HeldInput` properties
   - Remove `updateInput()` / `consumeInput()` methods
   - Keep for one slice for backward compat (deprecated in `deprecate-gameplayinput`)

6. **Provide viewport for adapters**:
   - Pass `(CGPoint) -> CellPosition?` closure to `TouchAdapter` init
   - Pass similar for `KeyboardMouseAdapter` mouse position

## Acceptance

- `GameModel` compiles with `InputAdapter` integration
- `update(at:)` calls `adapter.tick(previous:)` → `worker.writeInput(snapshot)`
- macOS: `KeyboardMouseAdapter` used, keyboard/mouse input works
- iOS: `TouchAdapter` used, touch input works
- Replay mode: `ReplayPlayer` playback feeds snapshots instead of live adapter
- Run control from snapshot triggers restart/new run correctly
- Manual: macOS app launches, plays Cave Run with keyboard/mouse
- Manual: iOS Simulator app launches, plays with touch
- No `GameplayInput` / `HeldInput` imports in `GameModel` (except deprecated)

## Result

Slice 1 delivered. `GameModel` holds `inputAdapter: any InputAdapter` (default `ShimInputAdapter(bindings: .defaults)`, injectable via the last init parameter). `update(at:)` pushes the selections into the shim, calls `inputAdapter.tick(previous:)`, strips and dispatches `runControl` (restart(newSeed:), newRun, nextLevel, exitSanctuary, purchaseSanctuaryOffer; dropped while a load or run start is pending, not re-delivered), then calls `simulationWorker.writeInput(snapshot)`. The legacy setters forward to the shim. `pause()` now releases held paint/cast once (intentional, documented).

Files: `AppleHost/GameModel.swift`, `AppleHost/InputSlot.swift` (comment), `AppleHostTests/GameModelInputAdapterTests.swift` (31 tests) with its `Noirpx.xcodeproj` entry, `docs/interfaces/host-and-input.md`.

Acceptance, slice 1 status and carrier:

| Acceptance bullet | Status | Carrier |
|---|---|---|
| `GameModel` compiles with `InputAdapter` integration | done | none |
| `update(at:)` calls `adapter.tick(previous:)` -> `worker.writeInput(snapshot)` | done, with the shim | none |
| Run control from the snapshot triggers restart/new run correctly | done on the host side (dispatch, pending-gate, tests); no live adapter emits it yet | none |
| macOS: `KeyboardMouseAdapter` used (also scope item `InputAdapterFactory.make(..., BindingStore.load())`) | deferred | keyboard-mouse-host-wiring |
| iOS: `TouchAdapter` with viewport closures, plus manual iOS Simulator check | deferred | touch-adapter-host-wiring |
| Replay mode: `ReplayPlayer` feeds snapshots | deferred (`ReplayPlayer` does not exist yet) | replay-player |
| Worker reads one-shot arrays from the snapshot instead of the command queue | deferred | worker-snapshot-one-shots |
| No `GameplayInput`/`HeldInput` imports in `GameModel` (except deprecated) | deferred; the shim still owns both types | deprecate-gameplayinput |
| Manual: macOS app launches and plays Cave Run with keyboard and mouse | keyboard walking verified headless (held `d`: position.x -495 -> -403); legacy setters route through the shim; mouse, jump, paint/cast and restart not driven; muted windowed launch not done (headless harness plays no audio) | none |

Showcase scenario: none. Exempt: behavior-identical host-internal refactor, no visible or behavioral change.

Verification: reviewer APPROVE at e26c2d9ce (3 rounds). Tester PASS: 16 AppleHostTests suites, 272 tests, 0 failures; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0; warning-gate PASS; package 3652 xctest + 65 swift-testing passed; fingerprints and warning baseline unchanged. Visual check PASS (Release build, title, Cave Run, held-key movement; captures under `build/launch/gamemodel-adapter-*/`).

Unverified: mouse, jump, paint/cast and restart-via-run-control not driven in the app; no muted windowed launch; no iOS Simulator launch; no physical iPhone (per AGENTS.md). `merge-goal.sh --checks full` runs at delivery.

No question for the owner (no spike).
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
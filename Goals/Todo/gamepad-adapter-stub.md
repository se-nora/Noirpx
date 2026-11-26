---
id: gamepad-adapter-stub
title: Implement GamepadAdapter stub (GCController → InputSnapshot)
status: todo
priority: 42
track: platform
depends: [input-snapshot-contract]
blocked-by: []
areas: [input-adapters]
group: input-controls-core
---

## Why

Gamepad support is deferred per PO decision, but the adapter protocol requires a stub implementation that exposes the dead-zone constant and returns a zeroed `InputSnapshot`. This ensures the factory pattern compiles on all platforms and the dead-zone configuration is in place for future implementation.

## Scope

Create `Sources/InputAdapters/GamepadAdapter.swift`:

1. **Stub implementation**:
   - `#if os(macOS) || os(iOS) || targetEnvironment(macCatalyst)` guard
   - `GamepadAdapter` class conforming to `InputAdapter`
   - Property `deadZone: Float = 0.15` (configurable via init)
   - `poll()` returns `InputSnapshot()` (all zeros/nils)
   - `reset()`, `suspend()`, `resume()` are no-ops

2. **Factory integration**:
   - `InputAdapterFactory.makeGamepad(deadZone: Float = 0.15) -> InputAdapter`
   - Returns `GamepadAdapter(deadZone: deadZone)`

3. **Future-proofing**:
   - Document where GCController observation would be added
   - Left stick X → `moveX` (−1, 0, 1 after dead zone)
   - Right stick X/Y → `castAim` (normalized, host converts to `CellPosition`)
   - Face buttons → jump, paint, cast, pause
   - D-pad / shoulder buttons → material/wand cycling, brush radius
   - Triggers → fluid actions

## Acceptance

- Adapter compiles on macOS and iOS (GameController framework available)
- `poll()` returns valid zeroed `InputSnapshot` without crashing
- `deadZone` property accessible and defaults to 0.15
- Factory method `makeGamepad()` returns `InputAdapter`
- Unit test: `testGamepadAdapter_stub` — returns zeroed snapshot, deadZone constant exposed
- No `GameController` types leak into `SimulationCore` or `GamePresentation`
- Full implementation deferred to `input-controls-gamepad` follow-up goal
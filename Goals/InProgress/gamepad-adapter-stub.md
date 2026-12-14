---
id: gamepad-adapter-stub
title: Implement GamepadAdapter stub (GCController → InputSnapshot)
status: inprogress
priority: 42
complexity: 2
track: platform
depends: [input-snapshot-contract, binding-store]
blocked-by: []
areas: [input-adapters-gamepad]
group: input-controls-core
---

## Why

Gamepad support is deferred per PO decision, but the adapter protocol requires a stub implementation that exposes the dead-zone constant and returns a zeroed `InputSnapshot`. This ensures the factory pattern compiles on all platforms and the dead-zone configuration is in place for future implementation.

## Scope

Create `Sources/InputAdapters/GamepadAdapter.swift`:

1. **Stub implementation conforming to `InputAdapter`**:
   - `#if os(macOS) || os(iOS) || targetEnvironment(macCatalyst)` guard
   - `static let adapterID = "gamepad"`
   - `static let displayName = "Gamepad"`
   - Property `deadZone: Float = 0.15` (configurable via init)
   - `init(bindings: BindingStore)` — ignores bindings for now
   - `func tick(previous: InputSnapshot) -> InputSnapshot` — returns `InputSnapshot.empty`
   - `func reset()` — no-op
   - `func updateBindings(_ bindings: BindingStore)` — no-op

2. **Factory integration**:
   - `InputAdapterFactory.allAdapters` includes `GamepadAdapter.self`
   - `InputAdapterFactory.make("gamepad", bindings:)` returns `GamepadAdapter`

3. **Future-proofing comments**:
   - Left stick X → `horizontal` (−1, 0, 1 after dead zone)
   - Right stick X/Y → `castAim` (normalized, host converts to `CellPosition`)
   - Face buttons → jump, paint, cast, pause
   - D-pad / shoulder buttons → material/wand cycling, brush radius
   - Triggers → fluid actions

## Acceptance

- Adapter compiles on macOS and iOS (GameController framework available)
- `tick(previous:)` returns valid zeroed `InputSnapshot.empty` without crashing
- `deadZone` property accessible and defaults to 0.15
- Factory method `make("gamepad", bindings:)` returns `InputAdapter`
- Unit test: `testGamepadAdapter_stub` — returns zeroed snapshot, deadZone constant exposed
- No `GameController` types leak into `SimulationCore` or `GamePresentation`
- Full implementation deferred to `input-controls-gamepad` follow-up goal
---
id: input-slot-migration
title: Replace InputPayload with InputSnapshot in InputSlot
status: todo
priority: 44
track: core
depends: [input-snapshot-contract]
blocked-by: []
areas: [simulation-worker]
group: input-controls-core
---

## Why

`InputSlot` currently stores `InputPayload` (with `controls`, `heldInput`, `castAim`, `selectedMaterial`, `paintCommands`, `fluidActions`, `wandSlotDelta`, `craftingActions`, `runControl`). This must be replaced with the unified `InputSnapshot` as the single source of truth for input state.

## Scope

Modify `AppleHost/InputSlot.swift`:

1. **Replace `InputPayload` with `InputSnapshot`**:
   - Remove `InputPayload` struct
   - Change stored value from `InputPayload` to `InputSnapshot`
   - Update `write(_:)` to accept `InputSnapshot`
   - Update `read()` to return `InputSnapshot`
   - Update `consumeTransient()` to clear one-shot fields in `InputSnapshot`:
     - `jumpPressed = false`
     - `paintCommands = []`
     - `fluidActions = []`
     - `wandSlotDelta = 0`
     - `wandMaterialDelta = 0`
     - `craftingActions = []`
     - `runControl = nil`
   - Held fields persist: `moveX`, `jumpHeld`, `paintHeld`, `castHeld`, `brushRadius`, `selectedMaterial`, `castAim`, `digitalButtons`

2. **Thread safety**:
   - Keep `os_unfair_lock` for main thread write / worker thread read
   - `consumeTransient()` mutates the snapshot in-place (worker thread only)
   - No allocation in hot path

3. **Backward compatibility** (temporary):
   - Keep `InputPayload` as `typealias InputPayload = InputSnapshot` for one slice
   - Or add computed properties to `InputSnapshot` for legacy field access
   - Remove in `deprecate-gameplayinput` slice

## Acceptance

- `InputSlot` compiles with `InputSnapshot` instead of `InputPayload`
- `write(_: InputSnapshot)` / `read()` / `consumeTransient()` work correctly
- Unit test: `InputSlot` write/read round-trip preserves all fields
- Unit test: `consumeTransient()` clears one-shot fields, preserves held fields
- No `os_unfair_lock` contention regression (telemetry: p95 tick time < 8ms)
- `SimulationWorker` can read snapshot and extract fields for `CaveRun.advance`
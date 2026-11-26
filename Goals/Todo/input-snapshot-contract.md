---
id: input-snapshot-contract
title: Define InputSnapshot and related types
status: todo
priority: 44
track: core
depends: [input-adapters-module]
blocked-by: []
areas: [input-adapters]
group: input-controls-core
---

## Why

The core of the input-controls system is a unified, deterministic `InputSnapshot` that replaces the fragmented `GameplayInputResult` + `HeldInput` + `InputPayload` pipeline. This single value type carries all input state for one simulation tick: digital buttons, analog axes, touch points, paint/cast commands, fluid actions, wand deltas, crafting actions, and run control requests.

## Scope

Create the following types in `Sources/InputAdapters/`:

1. **`InputSnapshot`** — The main contract (Sendable, Equatable, Codable):
   - `moveX: Int8` — −1 (left), 0, 1 (right)
   - `jumpPressed: Bool` — rising edge this tick
   - `jumpHeld: Bool` — level (held across ticks)
   - `paintHeld: Bool` — paint button held
   - `paintCell: CellPosition?` — target cell when painting
   - `castHeld: Bool` — cast button held
   - `castAim: CellPosition?` — aim cell when casting
   - `brushRadius: UInt8` — 1…10
   - `selectedMaterial: Material` — material for painting
   - `paintCommands: [(CellPosition, Material)]` — one-shot tap paints
   - `fluidActions: [FluidAction]` — collect/pour/throw flask
   - `wandSlotDelta: Int8` — +1 next, −1 prev, 0 none
   - `wandMaterialDelta: Int8` — +1 next, −1 prev, 0 none
   - `craftingActions: [CraftingAction]` — try craft, grid ops
   - `runControl: RunControlRequest?` — restart/new run/level/exit/purchase
   - `digitalButtons: UInt32` — 18-bit bitmask for PO-specified buttons

2. **Supporting enums** (Sendable, Equatable, Codable):
   - `FluidAction` — `.collect(at:)`, `.pour(at:)`, `.throwFlask(at:)`
   - `CraftingAction` — `.tryCraft`, `.placeInGrid(index:material:)`, `.clearGridSlot(index:)`, `.toggleGrid`
   - `RunControlRequest` — `.restart(newSeed:)`, `.newRun`, `.nextLevel`, `.exitSanctuary`, `.purchaseSanctuaryOffer(offerId:)`

3. **`InputAdapter` protocol** + `InputAdapterFactory`:
   - `poll() -> InputSnapshot` — called once per render frame
   - `reset()` — called on new run/restart
   - `suspend()` / `resume()` — app background/foreground
   - Factory: `makeDefault()`, `makeKeyboardMouse()`, `makeTouch()`, `makeGamepad(deadZone:)`

## Acceptance

- All types compile and are `Sendable`, `Equatable`, `Codable`
- `InputSnapshot` round-trips through JSON encode/decode without data loss
- `InputAdapter` protocol compiles with all required methods
- `InputAdapterFactory` provides all platform adapter constructors
- No dependencies on `AppleHost`, `AppKit`, `UIKit`, `GameController`
- Unit test: `testInputSnapshot_codable` passes
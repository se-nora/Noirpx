---
id: input-snapshot-contract
title: Define InputSnapshot and related types
status: inprogress
priority: 40
complexity: 4
track: core
depends: [input-adapters-module]
blocked-by: []
areas: [input-adapters]
runner: claude
group: input-controls-core
---

## Why

The core of the input-controls system is a unified, deterministic `InputSnapshot` that replaces the fragmented `GameplayInputResult` + `HeldInput` + `InputPayload` pipeline. This single value type carries all input state for one simulation tick: digital buttons, analog axes, paint/cast commands, fluid actions, wand deltas, crafting actions, and run control requests.

## Scope

Create the following types in `Sources/InputAdapters/`:

1. **`InputSnapshot`** — The main contract (Sendable, Equatable, Codable):
   - `horizontal: Int8` — −1 (left), 0, 1 (right)
   - `jump: Bool` — jump edge this tick (rising edge, true only one tick)
   - `heldJump: Bool` — jump held state (true while button physically held)
   - `paintHeld: Bool` — paint button held (mouse left / touch drag)
   - `paintCell: CellPosition?` — cell under cursor when painting
   - `castHeld: Bool` — cast button held (mouse right / touch long-press)
   - `castAim: CellPosition?` — aim cell for casting (updated every tick)
   - `brushRadius: UInt8` — 1…10 (radius 1 = single cell)
   - `selectedMaterial: Material` — material for painting
   - `paintClicks: [(CellPosition, Material)]` — one-shot paint clicks (discrete stamps)
   - `fluidActions: [FluidAction]` — collect/pour/throw flask
   - `wandSlotDelta: Int8` — +1 next, −1 prev, 0 none
   - `craftingActions: [CraftingAction]` — try craft, grid ops
   - `runControl: RunControlRequest?` — restart/new run/level/exit/purchase

2. **Supporting enums** (Sendable, Equatable, Codable):
   - `FluidAction` — `.collect(at:)`, `.pour(at:)`, `.throwFlask(at:)`
   - `CraftingAction` — `.tryCraft`, `.placeInGrid(index:material:)`, `.clearGridSlot(index:)`, `.toggleGrid`
   - `RunControlRequest` — `.restart(newSeed:)`, `.newRun`, `.nextLevel`, `.exitSanctuary`, `.purchaseSanctuaryOffer(offerId:)`

3. **`InputAdapter` protocol** + `InputAdapterFactory`:
   - `static var adapterID: String { get }`
   - `static var displayName: String { get }`
   - `init(bindings: BindingStore)`
   - `func tick(previous: InputSnapshot) -> InputSnapshot` — called once per simulation tick; receives previous tick's snapshot for edge detection
   - `func reset()` — called on run restart, app background
   - `func updateBindings(_ bindings: BindingStore)` — optional, for runtime binding changes
   - Factory: `allAdapters`, `make(_ adapterID: String, bindings: BindingStore)`

4. **`ShimInputAdapter`** — Transitional adapter wrapping existing `GameplayInput` + `HeldInput` → `InputSnapshot`:
   - Implements `InputAdapter` protocol
   - Uses `GameplayInput.consumeTick()` and `HeldInput` state to build `InputSnapshot`
   - Enables existing `GameModel` pipeline to work during migration
   - Removed in `deprecate-gameplayinput` slice

## Acceptance

- All types compile and are `Sendable`, `Equatable`, `Codable`
- `InputSnapshot` round-trips through JSON encode/decode without data loss
- `InputAdapter` protocol compiles with all required methods
- `InputAdapterFactory` provides all platform adapter constructors
- No dependencies on `AppleHost`, `AppKit`, `UIKit`, `GameController`
- Unit test: `testInputSnapshot_codable` passes
---
id: keyboard-mouse-adapter
title: Implement KeyboardMouseAdapter (NSEvent → InputSnapshot)
status: inprogress
priority: 44
complexity: 6
track: platform
depends: [input-snapshot-contract, binding-store]
blocked-by: []
areas: [input-adapters-macos]
runner: claude
group: input-controls-core
---

## Why

macOS needs a platform adapter that converts NSEvent keyboard and mouse input into the unified `InputSnapshot` contract. This replaces the existing `GameplayInput` + `InputMetalView_macOS` keyboard/mouse handling.

## Scope

Create `Sources/InputAdapters/KeyboardMouseAdapter.swift`:

1. **Conform to `InputAdapter` protocol**:
   - `static let adapterID = "keyboard-mouse"`
   - `static let displayName = "Keyboard & Mouse"`
   - `init(bindings: BindingStore)`
   - `func tick(previous: InputSnapshot) -> InputSnapshot`
   - `func reset()`
   - `func updateBindings(_ bindings: BindingStore)`

2. **Keyboard handling**:
   - Track pressed keys via `NSEvent.addLocalMonitorForEvents(matching: .keyDown/.keyUp)`
   - Map keys to logical actions using `BindingStore.keys(for: .moveLeft, platform: .macOS)` etc.
   - Hardcoded defaults (when bindings empty):
     - `A` / `Left Arrow` → `horizontal = -1`
     - `D` / `Right Arrow` → `horizontal = 1`
     - `Space` / `W` / `Up Arrow` → `jump` (edge), `heldJump` (level)
     - `S` / `Down Arrow` → (reserved for future dig/crouch)
     - `R` → `runControl = .restart(newSeed: false)`
     - `N` → `runControl = .newRun`
     - `1-9` / `0` → material/wand cycling (via `wandSlotDelta`)
     - `[` `]` → brush radius up/down
     - `C` `V` `B` → collect/pour/throw fluid
     - `Escape` → `runControl = .exitSanctuary` (pause handled in UI layer)

3. **Mouse handling**:
   - Track mouse position in view coordinates (via `NSEvent.mouseLocation` or view callback)
   - Convert to `CellPosition` using `FixtureViewport` (host provides viewport via closure)
   - Left drag → `paintHeld = true`, `paintCell` updates
   - Right drag/hold → `castHeld = true`, `castAim` updates
   - Left click (not drag) → `paintClicks.append((cell, material))`
   - Right click (not drag) → `castHeld` edge handled by held state

4. **Edge/level tracking in `tick(previous:)`**:
   - `jump` true only on key down (rising edge) this tick: `currentKeyDown && !previousKeyDown`
   - `heldJump` true while key held
   - `paintClicks` collected from mouse down events this tick
   - `fluidActions` from key presses this tick
   - `wandSlotDelta` from key presses this tick

5. **State tracking**:
   - Store previous tick's key states internally for edge detection
   - `reset()` clears all internal key states
   - `suspend()` / `resume()` clear keys on app background

## Acceptance

- Adapter compiles for macOS only (`#if os(macOS)`)
- `tick(previous:)` produces valid `InputSnapshot` with all fields populated
- Unit test: `testKeyboardMouseAdapter_horizontal` — left key → -1, right → 1, both → 0 (cancel)
- Unit test: `testKeyboardMouseAdapter_jumpEdge` — press → `jump` one tick, hold → `heldJump`
- Unit test: `testKeyboardMouseAdapter_paintClick` — left click → `paintClicks` one entry
- Manual: macOS app launches, WASD/arrows move character, space jumps, left-click paints, right-click casts
- No `AppKit` types leak into `SimulationCore` or `GamePresentation`
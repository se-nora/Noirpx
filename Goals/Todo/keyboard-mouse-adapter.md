---
id: keyboard-mouse-adapter
title: Implement KeyboardMouseAdapter (NSEvent → InputSnapshot)
status: todo
priority: 44
track: platform
depends: [input-snapshot-contract]
blocked-by: []
areas: [input-adapters, macOS]
group: input-controls-core
---

## Why

macOS needs a platform adapter that converts NSEvent keyboard and mouse input into the unified `InputSnapshot` contract. This replaces the existing `GameplayInput` + `InputMetalView_macOS` keyboard/mouse handling.

## Scope

Create `Sources/InputAdapters/KeyboardMouseAdapter.swift`:

1. **Keyboard handling**:
   - Track pressed keys via `NSEvent.addLocalMonitorForEvents(matching: .keyDown/.keyUp)`
   - Map keys to logical actions (configurable later; hardcoded defaults first):
     - `A` / `Left Arrow` → `moveX = -1`
     - `D` / `Right Arrow` → `moveX = 1`
     - `Space` / `W` / `Up Arrow` → `jumpPressed` (edge), `jumpHeld` (level)
     - `S` / `Down Arrow` → (reserved for future dig/crouch)
     - `Left Click` / `Mouse Button 1` → `paintHeld`, `paintCell` from mouse position
     - `Right Click` / `Mouse Button 2` → `castHeld`, `castAim` from mouse position
     - `R` → `runControl = .restart(newSeed: false)`
     - `N` → `runControl = .newRun`
     - `1-9` / `0` → material/wand cycling (via `wandSlotDelta`, `wandMaterialDelta`)
     - `[` `]` → brush radius up/down
     - `C` `V` `B` → collect/pour/throw fluid
     - `Escape` → `digitalButtons` pause bit

2. **Mouse handling**:
   - Track mouse position in view coordinates
   - Convert to `CellPosition` using `FixtureViewport` (host provides viewport)
   - Left drag → `paintHeld = true`, `paintCell` updates
   - Right drag/hold → `castHeld = true`, `castAim` updates

3. **Edge/level tracking**:
   - `jumpPressed` true only on key down (rising edge), consumed after one tick
   - `jumpHeld` true while key held
   - Same pattern for other one-shot buttons via `digitalButtons` bitmask

4. **Integration**:
   - `poll()` returns current `InputSnapshot`
   - `reset()` clears all held state and edges
   - `suspend()` / `resume()` clear keys on app background

## Acceptance

- Adapter compiles for macOS only (`#if os(macOS)`)
- `poll()` produces valid `InputSnapshot` with all fields populated
- Unit test: `testKeyboardMouseAdapter_moveX` — left key → -1, right → 1, both → 0 (cancel)
- Unit test: `testKeyboardMouseAdapter_jumpEdge` — press → `jumpPressed` one tick, hold → `jumpHeld`
- Manual: macOS app launches, WASD/arrows move character, space jumps, left-click paints, right-click casts
- No `AppKit` types leak into `SimulationCore` or `GamePresentation`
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

## Result

Adds `KeyboardMouseAdapter` (ID `keyboard-mouse`, macOS only), registered in
`InputAdapterFactory`. The goal text said "replaces" the existing
`GameplayInput` and `InputMetalView_macOS` handling; this goal only adds the
adapter. No host wiring: nothing in the host creates or ticks the adapter yet
(keyboard-mouse-host-wiring does that).

Files, all in `Sources/InputAdapters/`:
- `KeyboardMouseInput.swift`: the event seam, free of any windowing type.
- `KeyboardMouseAdapter.swift`: bindings-driven edges and levels, `suspend()`
  and `resume()`, `attach(to:)` and `detach()`.
- `KeyboardMouseAppKit.swift`: `init?(NSEvent)`.
- `InputAdapter.swift` (factory list) and the `InputAdapters.swift` header.

Docs: `docs/interfaces/host-and-input.md` and a PLAN.md decision.

Deviations from the goal text:
- Empty bindings mean unbound. There is no hardcoded default key table; keys
  come only from the `BindingStore` macOS keyboard section.
- Digits 1-9 and 0 do no wand or material cycling, and Escape is not mapped:
  `InputAction` has no such case (Escape, key 53, is `pause`, which the
  adapter leaves unmapped). Wand and radius keys follow the `BindingStore`
  defaults, not the goal text.
- `paintStrokes` stays empty, so "all fields populated" holds except for it.
- The manual WASD, jump and click check is dropped: the app does not use the
  adapter.

Tests: 81 `InputAdaptersTests` pass, with zero warnings;
`scripts/checks.sh --quick` with the warning gate exits 0; the boundary grep
for `AppKit|NSEvent|NSWindow` in SimulationCore and GamePresentation is empty.
Launch smoke: the title screen still starts (headless, version 0.361.0 on the
old base). No showcase scenario: nothing visible or behavioral changes
(exempt). QA skipped nothing: QA PASS.

Unverified: WASD, jump, paint and cast in the real app; the window-filtered
`NSEvent` monitor routing (not headless-testable); anything on iOS or a
physical device; performance.

Follow-ups, filed in Goals/Planning: keyboard-mouse-host-wiring,
snapshot-ui-requests, keyboard-mouse-paint-strokes.

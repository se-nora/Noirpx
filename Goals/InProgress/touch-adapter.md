---
id: touch-adapter
title: Implement TouchAdapter (UITouch → InputSnapshot)
status: inprogress
priority: 44
complexity: 6
track: platform
depends: [input-snapshot-contract, binding-store]
blocked-by: []
areas: [input-adapters-ios]
runner: claude
group: input-controls-core
---

## Why

iOS needs a platform adapter that converts UITouch input (on-screen buttons + drag gestures) into the unified `InputSnapshot` contract. This replaces the existing `InputMetalView_iOS` touch handling. Visual touch controls (virtual joystick, buttons) remain in `AppleHost` for this slice.

## Scope

Create `Sources/InputAdapters/TouchAdapter.swift`:

1. **Conform to `InputAdapter` protocol**:
   - `static let adapterID = "touch"`
   - `static let displayName = "Touch Screen"`
   - `init(bindings: BindingStore)`
   - `func tick(previous: InputSnapshot) -> InputSnapshot`
   - `func reset()`
   - `func updateBindings(_ bindings: BindingStore)`

2. **On-screen button regions** (logical zones, not visual layout):
   - Left third (bottom) → `horizontal = -1`
   - Center third (bottom) → `jump` (edge on touch down), `heldJump` (while held)
   - Right third (bottom) → `horizontal = 1`
   - Regions defined by normalized screen rects (0…1); configurable via `BindingStore` later
   - Multiple touches: if left + right held, `horizontal = 0` (cancel)

3. **Drag gestures** (anywhere not on button regions):
   - Touch drag → `paintHeld = true`, `paintCell` from touch position (via viewport)
   - Primary touch (first finger) used for paint
   - Touch end → `paintHeld = false`, `paintCell = nil`

4. **Long-press for cast**:
   - Touch held > 0.35s (not on button regions) → `castHeld = true`, `castAim` from touch position
   - Long-press threshold: 0.35s (matches typical iOS long-press recognizer)
   - Track long-press timer per touch ID

5. **Edge/level tracking in `tick(previous:)`**:
   - `jump` true only on touch down in jump region (rising edge): `touchBegan && !previousTouchInJumpRegion`
   - `heldJump` true while touch held in jump region
   - `paintClicks` from tap gestures (touch down + up without drag)
   - `horizontal` computed from active button regions this tick

6. **Viewport conversion**:
   - Accept `(CGPoint) -> CellPosition?` closure in `init` for screen→world conversion
   - Host (`GameModel` / `InputMetalView_iOS`) provides viewport

7. **State tracking**:
   - Store previous tick's touch states for edge detection
   - `reset()` clears all internal touch states
   - `suspend()` / `resume()` clear touches on app background

## Acceptance

- Adapter compiles for iOS only (`#if os(iOS)`)
- `tick(previous:)` produces valid `InputSnapshot` with all fields populated
- Unit test: `testTouchAdapter_dragPaint` — drag → `paintHeld = true`, `paintCell` updates
- Unit test: `testTouchAdapter_longPressCast` — hold > 0.35s → `castHeld = true`, `castAim` follows finger
- Unit test: `testTouchAdapter_horizontal` — left third → -1, right third → 1, both → 0
- Manual: iOS Simulator app launches, L/R/J zones move/jump, drag paints, long-press casts
- No `UIKit` types leak into `SimulationCore` or `GamePresentation`
- Works with existing `InputMetalView_iOS` touch event forwarding
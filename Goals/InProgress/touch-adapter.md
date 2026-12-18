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
## Result

Landed: platform-free `TouchAdapter` and `TouchInput`
(`Sources/InputAdapters/TouchInput.swift`, `TouchAdapter.swift`) with
bottom-30% left/centre/right zones (move left, jump, move right) and world
touch gestures (tap -> paint click, drag past the 10-point slop -> paint, long
press of 21 ticks = 0.35 s at 60 Hz -> cast), driven only by `touch:*` iOS
bindings. `TouchAdapterUIKit.swift` is the only iOS-only file (`#if os(iOS)`,
UITouch -> TouchInput). The adapter is registered in
`InputAdapterFactory.allAdapters` on every platform. 18 `TouchAdapterTests` and
`testMakeTouch` cover it; `docs/interfaces/host-and-input.md` and PLAN.md are
updated and a BindingStore comment is fixed.

Deviations from the goal text, decided in PLAN.md:

- The core is platform-free (only the UIKit bridge is `#if os(iOS)`), so it is
  tested on macOS.
- The long press is counted in ticks (no wall clock).
- `cellResolver` is a settable property because the `InputAdapter` protocol
  init is fixed to `init(bindings:)`.
- Host wiring (`InputMetalView_iOS` forwarding) and the manual iOS Simulator
  acceptance are deferred to the follow-up `touch-adapter-host-wiring`.

Evidence: reviewer APPROVE; `run-unit-tests.py --filter
'TouchAdapterTests|InputAdapterFactoryTests'` 24 passed;
`NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (the iOS Simulator
build compiled the UIKit bridge, warning gates PASS, xctest 3592 passed); QA
ACCEPT WITH LIMITS; PO ACCEPT.

Showcase scenario: none, exempt. Nothing consumes the adapter yet, so there is
no visible or behavioral change in the app (planned for
`touch-adapter-host-wiring`).

Visual check: UNVERIFIED. Smoke captures of the title and the cave run show the
app builds and renders with the adapter registered; touch gestures cannot be
driven because the adapter is unwired.

Unverified dimensions:

- The UIKit bridge has never run (a UITouch cannot be constructed in a test):
  id stability via `ObjectIdentifier`, bounds-origin subtraction, and phases
  that map to nil.
- No gesture was driven in any app or simulator.
- On-device feel of the 21-tick long press, the 10-point drag slop and the
  bottom-30% thirds layout.
- The goal file's manual acceptance (simulator launch, L/R/J zones, drag
  paints, long press casts) and "works with existing `InputMetalView_iOS`
  forwarding" are deferred, not met.

Known edges left as they are (reviewer minors):

- A huge finite `dragSlop` (above about 1e154) squares to infinity, so a drag
  never starts.
- A drag that crosses the slop off-grid gets no `paintPressed` edge but later
  reports `paintHeld` without a press.
- `Hashable` on the private Zone enum is redundant.

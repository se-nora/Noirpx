---
id: touch-adapter
title: Implement TouchAdapter (UITouch → InputSnapshot)
status: todo
priority: 44
track: platform
depends: [input-snapshot-contract]
blocked-by: []
areas: [input-adapters, iOS]
group: input-controls-core
---

## Why

iOS needs a platform adapter that converts UITouch input (on-screen buttons + drag gestures) into the unified `InputSnapshot` contract. This replaces the existing `InputMetalView_iOS` touch handling.

## Scope

Create `Sources/InputAdapters/TouchAdapter.swift`:

1. **On-screen button regions** (logical, not visual layout):
   - Left region (left 1/3 of screen bottom) → `moveX = -1`
   - Right region (right 1/3 of screen bottom) → `moveX = 1`
   - Jump button region (center bottom) → `jumpPressed` (edge on touch down), `jumpHeld` (while held)
   - These regions are fixed for this slice; layout config deferred to `input-touch-layout`

2. **Drag gestures** (anywhere on screen, not on buttons):
   - Touch drag → `paintHeld = true`, `paintCell` from touch position (converted via viewport)
   - Multiple simultaneous drags: use primary (first) touch for paint

3. **Long-press for cast**:
   - Touch held > 0.35s (not on button regions) → `castHeld = true`, `castAim` from touch position
   - Long-press threshold: 0.35s (matches typical iOS long-press recognizer)

4. **Touch point tracking**:
   - `InputSnapshot.touches: [TouchPoint]` — each touch with `id`, normalized `x/y` (0…1), `phase`
   - `TouchPoint.phase`: `.began`, `.moved`, `.ended`, `.cancelled`
   - Track up to 5 simultaneous touches (iOS limit)

5. **Edge/level tracking**:
   - `jumpPressed` true only on touch down in jump region (rising edge)
   - `jumpHeld` true while touch held in jump region
   - `digitalButtons` bitmask for 18 PO-specified buttons (map button regions to bits)

6. **Integration**:
   - `poll()` returns current `InputSnapshot`
   - `reset()` clears all touch state
   - `suspend()` / `resume()` clear touches on app background

## Acceptance

- Adapter compiles for iOS only (`#if os(iOS)`)
- `poll()` produces valid `InputSnapshot` with all fields populated
- Unit test: `testTouchAdapter_dragPaint` — drag → `paintHeld = true`, `paintCell` updates
- Unit test: `testTouchAdapter_longPressCast` — hold > 0.35s → `castHeld = true`, `castAim` follows finger
- Manual: iOS Simulator app launches, L/R/J buttons move/jump, drag paints, long-press casts
- No `UIKit` types leak into `SimulationCore` or `GamePresentation`
- Works with existing `InputMetalView_iOS` touch event forwarding
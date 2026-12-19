---
id: touch-aim-drag
title: Touch right-half drag for cast aim (iOS)
status: inprogress
priority: 42
complexity: 4
track: platform
depends: [input-adapters-module, input-snapshot-contract]
blocked-by: []
areas: [input-adapters-ios]
runner: claude
group: touch-wand-casting
---

## Why

iOS needs a cast-aim gesture equivalent to macOS mouse movement. The right half of the screen becomes an aim zone: dragging updates `castAim` continuously toward the touch point in world space, so the player can aim before pressing the cast button. This is the aim half of the move/aim/cast split.

## Scope

Create `Sources/InputAdapters/TouchAimDrag.swift`:

1. **Zone definition** — right half (x ≥ 0.5 × width) is the aim zone; touches here update aim, not paint or move
2. **Aim output** — on touch move in aim zone, convert touch point to `CellPosition` via the provided viewport closure and set `castAim`; on touch lift, keep last aim (do not clear)
3. **Viewport conversion** — accept `(CGPoint) -> CellPosition?` closure in `init`; host (`InputMetalView_iOS`) supplies viewport-based mapping
4. **InputSnapshot fields** — populate `castAim` every tick while a touch is active in the aim zone; leave `horizontal`/`jump`/`castHeld` unchanged from previous snapshot
5. **Edge/level tracking** — `tick(previous:)` pattern; aim follows finger continuously, no rising edge needed for aim itself
6. **reset()** — clears `castAim` to nil and active touch state
7. **No UIKit in GamePresentation/SimulationCore** — touch types inside `#if os(iOS)` boundary only

Wire into `GameModel.setCastAim(_:)` via the host (`InputMetalView_iOS` → `onAim` callback, existing path).

## Acceptance

- `TouchAimDrag` compiles for iOS only (`#if os(iOS)`)
- `tick(previous:)` returns valid `InputSnapshot` with `castAim` populated from touch position
- Unit test: `testTouchAimDrag_aimFollowsFinger` — drag across right half → `castAim` updates to cells under finger; left-half touch does not change `castAim`
- Unit test: `testTouchAimDrag_aimPersistsAfterLift` — touch ends → `castAim` retains last value
- No UIKit types leak into `SimulationCore` or `GamePresentation`
- Right-half drag does not trigger paint or castHeld

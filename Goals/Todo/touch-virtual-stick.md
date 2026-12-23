---
id: touch-virtual-stick
title: Touch virtual stick for move/jump (left half)
status: todo
priority: 42
complexity: 4
track: platform
depends: [input-adapters-module, input-snapshot-contract]
blocked-by: [touch-sibling-goals-reconcile]
areas: [input-adapters-ios]
runner: claude
group: touch-wand-casting
---

## Owner decision (2026-12-23)

Nora: firing on iPhone is a button. Touching the game world does not fire, and
holding a finger still does not fire.

Assumed until she says otherwise: the fire button is held to fire, the existing
movement buttons stay, a world touch sets the aim, and a paint switch turns
world touch back into placing material. No virtual stick.

This overrides conflicting text below until touch-sibling-goals-reconcile
rewrites it.

## Why

iOS Cave Run lacks wand casting because touch input only drives material paint. The left-half virtual stick is the first slice of the touch control scheme: it converts drags on the left half of the screen into `GameplayInput`-style horizontal movement plus jump-on-tap, keeping move/jump separate from aim/cast on the right half.

## Scope

Create `Sources/InputAdapters/TouchVirtualStick.swift`:

1. **Zone definition** — left half (x < 0.5 × width) is the stick zone; normalize touch position within the zone to a direction vector (−1…1, −1…1)
2. **Horizontal output** — map X component of stick direction to `horizontal: Int8` (−1 left, 0 neutral, 1 right), with dead zone at center (±0.15) to prevent drift
3. **Jump output** — touch-down inside stick zone emits a rising-edge `jump = true` for one tick; `heldJump = true` while touch remains in stick zone
4. **Edge tracking** — implement `tick(previous: InputSnapshot) -> InputSnapshot` pattern: jump true only on transition from not-in-stick to in-stick
5. **InputSnapshot fields** — populate `horizontal`, `jump`, `heldJump`; leave `castHeld`, `castAim`, `paintHeld`, etc. unchanged from previous snapshot
6. **reset()** — clears stick state and pending jump edge
7. **No UIKit in GamePresentation/SimulationCore** — keep all touch types inside `#if os(iOS)` adapter boundary; host provides screen-to-viewport conversion

Wire the adapter output into `GameModel` via `setKeyboard(_:)` (existing path) so horizontal/jump flow into `InputPayload.controls` unchanged.

## Acceptance

- `TouchVirtualStick` compiles for iOS only (`#if os(iOS)`)
- `tick(previous:)` returns valid `InputSnapshot` with `horizontal`/`jump`/`heldJump` populated
- Unit test: `testTouchVirtualStick_horizontal` — left third → −1, right third (within stick zone) → 1, center → 0, both sides cancel → 0
- Unit test: `testTouchVirtualStick_jumpEdge` — touch down in stick zone → `jump = true` one tick only; held while down → `heldJump = true`
- No UIKit types leak into `SimulationCore` or `GamePresentation`
- Left-half drag does not trigger `castHeld` or `castAim` (separation of concerns)

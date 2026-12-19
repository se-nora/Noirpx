---
id: touch-aim-drag-routing
title: Route TouchAimDrag in the iOS host
status: planning
priority: 48
complexity: 5
track: platform
depends: [touch-adapter-host-wiring]
blocked-by: [touch-sibling-goals-reconcile]
areas: [input-adapters-ios, host, app-host]
group: touch-wand-casting
runner: claude
---

## Why

`TouchAimDrag` (Sources/InputAdapters/TouchAimDrag.swift) exists and is tested
with synthetic `TouchInput` values, but nothing routes it: no host feeds it
touches, gives it a view size and cell resolver, or reads its aim.

## Scope

- `AppleHost/InputMetalView_iOS.swift` feeds `TouchAimDrag` the non-HUD touches
  and sets its `viewSize` and `cellResolver`, updating both when the view
  resizes or the camera moves.
- Its aim reaches `onAim` / `GameModel.setCastAim`, or the input slot.
- Decide the `castAim` precedence against `TouchAdapter`'s long-press aim
  (`TouchAdapter.swift` emits `castAim` only while `castHeld`).
- Resolve the overlap of the right half with `touch:rightThird`, drag-to-paint
  and long press: a drag that begins in the right half must not paint or cast.
- Reset the component when the app goes to the background.
- Rewrite the "not routed" sub-bullet in docs/interfaces/host-and-input.md and
  add the type to the `InputAdapters.swift` module doc once it is routed.
- touch-sibling-goals-reconcile item 2 points at Goals/Todo/touch-aim-drag.md,
  which is now merged; the original goal text lives in Goals/Merged/. Update
  that pointer when the reconcile pass runs.
- Out of scope: the virtual stick and the cast button.

## Acceptance

- An iOS Simulator drag in the right half moves the aim and does not paint or
  cast.
- Unit tests cover the `castAim` precedence rule.
- No UIKit type reaches SimulationCore, GamePresentation or the platform-free
  InputAdapters files.

## Drop rule

If Nora keeps the landed scheme in touch-sibling-goals-reconcile, drop this goal
and delete `TouchAimDrag.swift` and `TouchAimDragTests.swift`.

## Result

Written at delivery.

---
id: touch-adapter-host-wiring
title: Wire TouchAdapter into the iOS host
status: planning
priority: 46
complexity: 6
track: platform
depends: [touch-adapter, input-slot-migration, simulation-worker-input, gamemodel-adapter, worker-snapshot-one-shots]
blocked-by: []
areas: [input-adapters-ios, host, app-host]
runner: claude
---

## Why

`TouchAdapter` exists and is tested with synthetic `TouchInput` values, but no
host forwards touches to it, gives it a view size and cell resolver, or ticks
it. The manual iOS acceptance that touch-adapter could not run belongs here.

## Scope

- `AppleHost/InputMetalView_iOS.swift` forwards non-HUD touches to the
  `TouchAdapter` as `TouchInput` (through `TouchInput(_:in:)`) after the HUD
  hit-test. The HUD hit-test keeps winning: a touch the HUD claims never
  reaches the adapter.
- The host sets the adapter's `viewSize` and `cellResolver` (a settable
  property, not an init closure) and updates both when the view resizes or the
  camera moves.
- The adapter reports a tap only in `InputSnapshot.paintClicks`, which the
  worker ignores until worker-snapshot-one-shots; hence that dependency.
- Ticking: the host (GameModel tick path) ticks the adapter once per input step
  and passes the snapshot through the input slot. Coordinate with
  Goals/Todo/gamemodel-adapter.md: this goal owns view forwarding, `viewSize`
  and `cellResolver`; gamemodel-adapter owns ticking the adapter (the same
  split as keyboard-mouse-host-wiring).
- Settle the overlap of HUD held controls (`controlTouches`) with world
  touches: a finger that began on a HUD control stays with the HUD until it
  lifts, and a finger that began in the world is never handed to a HUD control.
- Settle the difference between paint-on-touch-down (the existing iOS
  behaviour) and the adapter's tap -> click and drag-to-paint (drag past the
  slop), and keep one of them on purpose.
- Suspend and resume the adapter on app background and foreground, so no touch
  stays held.
- Decide whether a drag that crosses the slop off-grid and then moves onto the
  grid needs a `paintPressed` edge (the adapter reports `paintHeld` without a
  press there), and change the adapter if it does.
- Out of scope: new touch controls (virtual stick, aim drag, cast button; see
  touch-sibling-goals-reconcile), gamepad, macOS.

## Acceptance

- iOS Simulator app launches; L/R/J zones move/jump; drag paints; long-press
  casts. (Deferred from touch-adapter; checked by driving the Simulator app and
  capturing each interaction.)
- Works with existing InputMetalView_iOS touch event forwarding.
- A touch on a HUD control does not paint or cast, and a touch that began in
  the world does not press a HUD control.
- Sending the app to the background and back leaves no held movement, jump,
  paint or cast.
- Headless or state evidence shows each interaction where a route can drive it
  (docs/game-states.md); what only the Simulator can show is recorded as such.
- A unit test covers the drag-onto-grid press-edge decision.
- Showcase decision: a scenario is added if the wiring changes visible
  behaviour (touch input is not reachable by the sandbox scenarios, so the
  Result says why if none fits).
- No UIKit type reaches SimulationCore, GamePresentation or the platform-free
  InputAdapters files.

## Result

Written at delivery.

---
id: gamepad-host-wiring
title: Wire GamepadAdapter into the macOS and iOS hosts
status: planning
priority: 40
complexity: 6
track: platform
depends: [gamepad-adapter-real, keyboard-mouse-host-wiring, touch-adapter-host-wiring, worker-snapshot-one-shots]
blocked-by: []
areas: [input-adapters, host, app-host]
runner: claude
---

## Why

gamepad-adapter-real makes `GamepadAdapter` produce snapshots, but no host
creates it or follows controller connections, so a controller would still do
nothing in the app. input-controls asks for the same logical actions from
keyboard, gamepad and touch.

## Scope

- The macOS and iOS hosts create a `GamepadAdapter` from the loaded
  `BindingStore` and feed it the active controller, including one connected or
  disconnected during a run.
- `GameModel` holds one `InputAdapter`. Decide in refinement how a controller
  works beside the keyboard or touch adapter (switch to the device used last,
  or combine the snapshots), so that no press is lost or applied twice.
- Supply what the adapter needs to turn the right stick into a `castAim` cell,
  as gamepad-adapter-real decided.
- Release held input on disconnect, pause, app background and focus loss.

Out of scope: the mapping itself (gamepad-adapter-real), menu navigation by
controller, on-screen button hints, remapping UI, haptics.

## Acceptance

- Hosted tests with synthetic controller values show move, jump, paint and cast
  reaching the simulation through `InputSnapshot`, each press applied once.
- Tests cover connecting during a run, disconnecting with a button held, and
  using the keyboard or touch while a controller is connected.
- Without a controller, keyboard and touch behave as before.
- No GameController type reaches SimulationCore or GamePresentation.
- Result lists play with a physical controller on macOS and iOS as open until a
  person has done it.

## Result

Written at delivery.

---
id: gamepad-adapter-real
title: Map game controllers to InputSnapshot
status: planning
priority: 40
complexity: 5
track: platform
depends: [gamepad-adapter-stub]
blocked-by: []
areas: [input-adapters]
runner: claude
---

## Why

`GamepadAdapter` is a stub that always returns an empty snapshot, so a
controller does nothing. input-controls asks for the same logical actions from
keyboard, gamepad and touch.

## Scope

- A platform-free core that turns stick, trigger and button values into an
  `InputSnapshot`, using the `gamepad` section of `BindingStore` and the
  existing dead zone.
- Held state, one-tick edges, `reset()` and disconnect while a button is held.
- How the right stick becomes a `castAim` cell: decide in refinement, since the
  adapter does not know the character's position.
- GameController types only in one guarded bridge file, with its entry in the
  allowed table of `PlatformBoundaryTests`.

Out of scope: creating the adapter in the apps and following controller
connections (gamepad-host-wiring), remapping UI, haptics.

## Acceptance

- Tests with synthetic values cover the dead-zone edges, move, both directions,
  held jump, a jump between ticks, cast, paint and disconnect.
- The parity tests compare gamepad with keyboard for move, jump and cast, and
  pin any intended difference.
- `PlatformBoundaryTests` passes and still rejects an unguarded import.
- Result lists the check with a physical controller as open until a person has
  done it.

## Result

Written at delivery.

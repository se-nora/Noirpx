---
id: keyboard-mouse-host-wiring
title: Wire KeyboardMouseAdapter into the macOS host
status: planning
priority: 45
complexity: 6
track: platform
depends: [keyboard-mouse-adapter, input-slot-migration, simulation-worker-input, gamemodel-adapter, worker-snapshot-one-shots]
blocked-by: []
areas: [input-adapters-macos, host, app-host]
runner: claude
---

## Why

`KeyboardMouseAdapter` exists and is tested with synthetic events, but no host
creates it, attaches it to the game window, or feeds its snapshot to the
simulation. The WASD, jump, paint and cast acceptance check that
keyboard-mouse-adapter could not run belongs here.

## Scope

- The macOS host creates a `KeyboardMouseAdapter` from the loaded
  `BindingStore`, calls `attach(to:)` for the game window, ticks it once per
  simulation input step and passes the snapshot through the input slot that
  input-slot-migration provides.
- Pointer events from the Metal view reach the adapter as
  `KeyboardMouseInput` values, with the host's cell resolver.
- Suspend and resume on app background and window focus changes.
- The adapter reports paint clicks, collect/pour/throw, wand-slot, crafting and
  run-control keys only in snapshot fields that the worker ignores until
  worker-snapshot-one-shots; hence that dependency. Those keys keep working
  after the wiring.
- Out of scope: paint strokes (keyboard-mouse-paint-strokes), UI requests
  (snapshot-ui-requests), iOS.

## Acceptance

- In the macOS app, A/D and the arrow keys move the player, Space and W jump,
  left click paints, right click casts, matching the existing behaviour.
- The headless route and a launch capture show each interaction (visual check
  required).
- No AppKit type reaches SimulationCore or GamePresentation.
- On first launch the macOS host writes `~/Library/Application Support/Noirpx/bindings.json`
  with the BindingStore defaults (keyboard, gamepad, touch); on later launches it loads that
  file, and an edited binding takes effect (test plus manual check).

## Result

Written at delivery.

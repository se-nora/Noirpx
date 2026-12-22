---
id: touch-remaining-actions
title: Give touch the remaining snapshot actions
status: planning
priority: 40
complexity: 5
track: platform
depends: [touch-sibling-goals-reconcile, touch-adapter-host-wiring, worker-snapshot-one-shots]
blocked-by: []
areas: [input-adapters-ios, input-adapters, host, app-host]
runner: claude
---

## Why

`KeyboardMouseAdapter` emits fluid, wand-slot, crafting, run-control and
brush-radius actions; `TouchAdapter` emits none of them. input-controls asks
for the same logical actions from keyboard, gamepad and touch.

## Scope

- For each of these actions, decide in refinement whether touch reaches it
  through a HUD control or a `TouchAdapter` input, following the control
  scheme the project owner chose.
- Each action reaches the simulation through `InputSnapshot`, once per press.

Out of scope: choosing the move, aim and cast scheme
(touch-sibling-goals-reconcile), gamepad, remapping UI.

## Acceptance

- A test per action shows that the touch route and the keyboard give the same
  snapshot action, applied once.
- Any action deliberately left out on touch is named with its reason in
  docs/interfaces/host-and-input.md and pinned by a test.
- Result lists what was not observed in the iOS Simulator.

## Result

Written at delivery.

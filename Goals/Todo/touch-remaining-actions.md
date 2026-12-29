---
id: touch-remaining-actions
title: Give touch wand-slot, crafting and flask controls
status: todo
priority: 40
complexity: 5
track: platform
depends: [touch-sibling-goals-reconcile, touch-adapter-host-wiring]
blocked-by: []
areas: [ui, hud, app-host]
runner: claude
refinement-costs: 1.60
refinement-costs-architect: 0.45
refinement-costs-manager: 1.08
refinement-costs-po: 0.07
---

## Why

PLAN.md pillar 5 (responsive input). On touch there is no way to switch wand
slot, craft, or use the flask, which the keyboard can.

## Scope

Each is a HUD tap that makes the same `GameModel` call as its key; if
worker-snapshot-one-shots has landed, use whatever path the keyboard action then
takes.

- Wand slot: tapping `WandSlotStrip` selects the next slot
  (`cycleWandSlot(1)`). Give the strip a hit region at least 44 pt high.
- Crafting: a button drawn only while `craftingAllowed`, using the existing
  `toggleCrafting` tag.
- Flask: collect, pour and throw buttons, shown only when usable, aimed with the
  current touch aim.
- A button that appears and disappears keeps a fixed place, so nothing shifts
  under a thumb.
- Brush radius is already reachable (long-press MAT for larger, two-finger tap
  in paint mode for smaller) and restart and new run are in the pause menu:
  document them, add nothing.
- Name any keyboard action deliberately left off touch, with its reason, in
  docs/interfaces/host-and-input.md, and pin it with a test.

Inventory, map, pause, material picker and sanctuary actions already work by
touch: leave them.

Out of scope: move, aim and fire controls, gamepad, remapping.

## Acceptance

- A test per new control shows the same `GameModel` call as the key, once per
  tap.
- The crafting button is absent when crafting is not allowed.
- Flask actions use the touch aim.
- UI catalog entries show the new controls, with hit regions at least 44 pt that
  overlap nothing in portrait and landscape.
- README.md no longer says iOS lacks crafting.
- The Result lists what was not observed in the iOS Simulator.

## Result

Written at delivery.

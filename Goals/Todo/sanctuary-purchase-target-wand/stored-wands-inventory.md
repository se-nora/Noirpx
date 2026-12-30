---
id: stored-wands-inventory
title: Ten stored wand slots and a screen to move wands
status: todo
priority: 14
complexity: 7
epic: spells-and-wands
depends: [wand-active-slots]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, hud, ui]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillar 4. The owner wants wand inventory slots beyond the four active
ones, 10 for now and changeable (2026-12-30).

## Scope

- Ten stored wand slots. Only active slots cast and have hotkeys.
- The Tab inventory panel (display only today) becomes a slot grid: choose a
  slot, then a destination, to move or swap, by click and by tap. One core
  `move` command. The selected index stays on its slot number.
- Discard a wand with a second-press confirmation, so a full inventory is not a
  dead end.
- A bought wand goes to a free active slot, then a free stored slot, else it is
  refused.
- The count joins `InventoryLimits` and its launch override.
- The panel does not pause. Grid clicks never reach the world.
- Overlaps: `found-wand-swap` can take a wand into a free slot and refuse or swap
  only when full. `creature-carried-wand-drop`: a full player inventory leaves
  the wand on the ground.

Non-goals: spells, items, dropping wands into the world, drag and drop.

## Acceptance

- Moving or swapping keeps each wand's spells, mana, cooldowns and random
  stream.
- With four active wands a purchase lands in stored slot 1; with all 14 full it
  is refused and gold is kept.
- A stored wand cannot cast; its mana still recovers.
- Grid positions survive save and load.
- A click or tap on the grid paints and casts nothing.
- The grid fits the smallest phone layout; UICatalog entries show it empty,
  mixed and full.

## Result

Written at delivery.

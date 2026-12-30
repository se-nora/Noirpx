---
id: stored-items
title: Ten stored item slots in the inventory screen
status: todo
priority: 16
complexity: 4
track: noita
depends: [stored-wands-inventory, item-active-slots]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, hud, ui]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillar 4. The owner wants 10 item inventory slots beside the four active
ones (2026-12-30).

## Scope

- Ten stored item slots in the slot grid, with the same move, swap and
  discard-with-confirmation as wands.
- Pickups and purchases that find no active room use a free stored slot.
- The count joins `InventoryLimits` and its launch override.

Non-goals: using a stored item, new item kinds.

## Acceptance

- Moving or swapping keeps each flask's contents exactly.
- A new flask goes to a free active slot, then a stored one, else it is refused
  as `item-active-slots` says.
- Stored items survive save and load in place.
- A UICatalog entry shows the grid with stored items.

## Result

Written at delivery.

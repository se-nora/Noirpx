---
id: spell-inventory
title: Loose spells are kept in 32 spell slots
status: todo
priority: 15
complexity: 7
epic: spells-and-wands
depends: [stored-wands-inventory, wand-edit-sends-rearrangement, editing-session]
blocked-by: []
areas: [sim-rules, persistence-core, game-presentation, app-host, hud]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillar 3 (wand building). Removing a spell from a wand destroys it, and
a new spell overwrites the selected one when the wand is full. The owner asked
for 32 spell inventory slots (2026-12-30).

## Scope

- 32 spell slots, shown in the inventory panel and beside the wand editor.
- Removing a spell in the editor stores it; a stored spell can be placed in a
  wand. The rearrangement command gains inventory slots as source and
  destination.
- A bought or crafted spell takes an empty slot of the selected wand, else a
  spell inventory slot. It never overwrites a spell.
- The count joins `InventoryLimits` and its launch override.
- Spells are edited only where wand editing is allowed today.
- Overlaps: `spell-glyph-pickups` sends a glyph here when the wand is full;
  whichever of the two lands second does that.

Non-goals: editing elsewhere, stacking, sorting, selling spells.

## Acceptance

- No edit changes how many of each spell the wands and the inventory hold
  together.
- With the wand and the inventory full a purchase keeps the gold and a craft
  keeps the ingredients.
- An edit based on outdated contents is refused.
- Every slot survives save, load and the next level.
- UICatalog entries show the spell slots empty and full, including the smallest
  phone layout.

## Result

Written at delivery.

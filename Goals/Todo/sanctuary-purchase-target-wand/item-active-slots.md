---
id: item-active-slots
title: Four item slots on keys 5-8, holding flasks
status: todo
priority: 13
complexity: 7
epic: player
depends: [active-wand-switch, flask-only-liquid-inventory, run-readout]
blocked-by: []
areas: [sim-rules, character, persistence-core, app-host, hud]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillars 2 and 4. A run carries one flask. The owner asked for four
active item slots with hotkeys 5-8, "can be flasks, other items" (2026-12-30).

## Scope

- An item type whose only kind today is the flask (16 cells, mixed liquids,
  kept when thrown). No other item kind is added.
- Four active item slots, the starting flask in the first. Keys 5-8, click or
  tap select; selecting does not use the item.
- Collect, pour, throw (V, B, T) and placing liquid act on the selected flask.
  Item use obeys the same gate as other player fluid actions
  (`player-fluid-actions-gated`).
- Picked-up or bought liquid fills an empty flask first, then a new flask in a
  free slot; with no room a pickup stays on the ground and a purchase is refused
  before gold is spent.
- The HUD flask row becomes the four item slots.
- The count joins `InventoryLimits` and its launch override; keys follow the
  counts, wands first.
- Saved with the run.
- Overlaps: `character-paint-input-macos`, `character-paint-input-ios` and
  `character-paint-flask-hud` take the liquid from the selected item slot.

Non-goals: new item kinds, throw physics, wand parts as items, stored item
slots, the streamed run.

## Acceptance

- Two flasks hold different liquids; pouring changes only the selected one.
- With no room a pickup stays on the ground and a purchase keeps the gold.
- Throwing empties the flask and leaves it in its slot.
- With an empty slot selected V, B and T do nothing.
- Flasks survive save, load and the next level.
- A showcase scenario pours from two flasks.

## Result

Written at delivery.

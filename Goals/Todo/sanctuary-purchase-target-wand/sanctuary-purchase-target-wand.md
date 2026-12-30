---
id: sanctuary-purchase-target-wand
title: The inventory works as one whole for wands, spells and items
status: todo
priority: 24
complexity: 3
track: noita
depends: [active-wand-switch, wand-active-slots, stored-wands-inventory, spell-inventory, item-active-slots, stored-items, streamed-run-wand-inventory, streamed-run-item-slots, streamed-run-spell-inventory]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, hud]
runner: claude
group: sanctuary-purchase-target-wand
refinement-costs: 8.16
refinement-costs-architect: 2.74
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 4.01
refinement-costs-po: 1.05
---

## Why

PLAN.md pillar 4 (descent and run structure). The goal started as one question:
which wand does a sanctuary purchase go to? Today `CaveRun` holds two wands and
only `wands[0]` casts, is edited and receives purchases; the second is inert.
The project owner answered with the wider feature (2026-12-30, binding):

> we need an inventory, for wands, for spells, for items
> the number hotkeys should switch between wands, only 4 wands can be active at
> once, inventory slots outside of the "active" slots should be a number that is
> changeable, the active slots should also be configurable as I want to play
> with the numbers, for now: 4 wand active slots, 10 inventory slots for wands,
> 4 active item slots, 10 inventory slots for items, 32 spell inventory slots
> the items should have hotkeys 5-8 (can be flasks, other items)

The sub-goals build it. This parent closes the group: the whole inventory holds
together in both run kinds, and the owner can try other slot counts.

## Decisions for the whole group

Taken at refinement; each follows from the owner's words or is a reversible
default.

- One `SimulationCore` value type owns the inventory, and both run kinds use it,
  so the streamed run goals are wiring only.
- Counts live in one place: 4 active wands, 10 stored wands, 4 active items,
  10 stored items, 32 spells. Stored slots are extra: 14 wands in all, 14 items.
- "I want to play with the numbers": each count can also be overridden at launch
  for new runs, without a rebuild. A saved run keeps the counts it started with.
  An invalid or too large value is refused with an error naming the argument,
  never clamped or ignored.
- Hotkeys follow the counts: number keys 1-9 then 0 go to the active wand slots
  first, then the active item slots (4 + 4 gives 1-4 and 5-8). A slot past the
  tenth is chosen by click or tap only.
- Full means refused: nothing is overwritten and no gold is spent.
- The inventory screen does not pause the game.
- Wands and items can be moved anywhere; spells only where wand editing is
  allowed today.
- 5-8 select an item, they do not use it: V, B and T act on the selection.
- Flasks are the only item kind that exists. No new item kind is invented here,
  so 5-8 hold flasks until a goal adds another. Say this in the merge report.
- Number keys stop choosing free-brush materials; F and Q still do. Name this
  removed shortcut in the merge report. It does not settle the
  `run-free-brush-gate` owner question.
- Wand parts stay their own list and take no item slot.

## Scope

- A scripted run that uses the whole inventory, in Cave Run and in Streamed Run:
  buy and switch wands, move wands, items and spells between slots, save, load
  and compare.
- One test that runs the inventory with counts other than the defaults.
- `docs/interfaces/` states the slot rules, keys and launch overrides as built,
  and `PLAN.md` records the inventory decision.
- Fix what these checks find. Non-goals: new item kinds, stacking, sorting,
  drag and drop, controller mapping, new shop offers or prices.

## Acceptance

- A sanctuary purchase goes where the owner's direction puts it: a bought wand
  to a free wand slot, a bought spell to an empty slot of the selected wand and
  otherwise the spell inventory. Shown in both run kinds.
- With other counts given at launch (for example 3 active and 2 stored wands),
  a new run has exactly those slots, hotkeys follow them, and a saved default
  run still loads with its own counts.
- After save and load, every wand, item and spell is in the slot it was in.
- Replays of one scripted input give equal digests.

## Result

Written at delivery.

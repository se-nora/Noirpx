---
id: streamed-run-spell-inventory
title: The streamed run keeps loose spells
status: todo
priority: 24
complexity: 4
epic: spells-and-wands
depends: [spell-inventory, streamed-run-wand-inventory, streamed-shop-wand-editing]
blocked-by: []
areas: [sim-rules, persistence-core, streaming, app-host, hud]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillar 3. Spell slots must also hold in Streamed Run, which is meant to
replace Cave Run.

## Scope

- The spell inventory and its rules from `spell-inventory` in the streamed run;
  editing only at the shop counter.
- Saved with the streamed run; size limits and version change.

Non-goals: editing elsewhere.

## Acceptance

- No edit changes how many of each spell the wands and the inventory hold
  together.
- Leaving the counter in the middle of an edit loses no spell.
- Spell slots survive room eviction, save and resume.

## Result

Written at delivery.

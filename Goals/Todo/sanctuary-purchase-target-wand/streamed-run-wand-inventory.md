---
id: streamed-run-wand-inventory
title: The streamed run has the same wand slots
status: todo
priority: 22
complexity: 5
epic: spells-and-wands
depends: [stored-wands-inventory, streamed-shop-core]
blocked-by: []
areas: [sim-rules, persistence-core, streaming, app-host, hud]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillar 4. Streamed Run is meant to replace Cave Run and holds one wand.
Without this, making it the default would remove the wand inventory.

## Scope

- `StreamedRun` uses the same inventory type for active and stored wands, with
  the same keys, HUD bar and panel. It starts with one wand.
- The streamed save holds the wand list; its size limits and version change.
- Shop wands go to free slots.
- Order: Streamed Run should not become the default
  (`continuous-world-default-run`) before this group's streamed goals land.
- Overlaps: `streamed-run-save-live-wand`; whichever lands second saves every
  wand's state.

Non-goals: items, spells.

## Acceptance

- Buy a wand, switch, cast, leave the room until it is evicted, save and resume:
  the digest equals the uninterrupted run.
- Results are the same with one and several workers.
- The largest possible save is within the declared size limit.

## Result

Written at delivery.

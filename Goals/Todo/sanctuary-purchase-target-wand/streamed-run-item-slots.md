---
id: streamed-run-item-slots
title: The streamed run has the same item slots
status: todo
priority: 23
complexity: 4
track: noita
depends: [streamed-run-wand-inventory, stored-items, streamed-run-flask]
blocked-by: []
areas: [sim-rules, persistence-core, streaming, app-host, hud]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillar 4. The item inventory must also hold in Streamed Run, which is
meant to replace Cave Run.

## Scope

- The active and stored item slots on the streamed run's flask. Flask drops,
  discarded today, become collectible.
- Saved with the streamed run; size limits and version change.

Non-goals: new item kinds.

## Acceptance

- The rules of `item-active-slots` and `stored-items` hold in the streamed run.
- Items survive room eviction, save and resume, with equal digests to the
  uninterrupted run.

## Result

Written at delivery.

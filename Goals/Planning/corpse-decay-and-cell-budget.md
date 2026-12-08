---
id: corpse-decay-and-cell-budget
title: Bound accumulated remains cells in long runs
status: planning
priority: 55
complexity: 5
track: noita
depends: [creature-corpse-loot-carry]
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why
Every death adds up to 24 permanent corpse, bone and fluid cells. In a large or
streamed world with many kills, these active powder cells add simulation cost
and visual clutter without limit. The project owner prioritizes a big world
over exact replay, so a remains budget may be needed before world streaming
spawns creatures at scale.

## Scope
First measure the active-cell count and tick cost of remains after a scripted
long cave run with many kills. If the measurement exceeds the performance
budget in PLAN.md, add deterministic corpse decay (corpse cells age into ash or
empty after a fixed number of ticks) or a per-chunk remains budget, recorded as
a PLAN.md decision. Out of scope: mass-death command truncation (separate, and
already documented).

## Acceptance
- A benchmark records the remains cell count and tick-time delta after K kills
  over T ticks, with the numbers written into the goal Result.
- If a mechanism lands: remains cells stay at or below the chosen bound over
  the benchmark, and seeded replay through decay is identical.

Open before Todo: values for K and T and the cost threshold that triggers the
mechanism; decay versus budget, chosen from the measurement.

---
id: persistent-lava-budget-and-balance
title: Persistent lava: measure streaming acting-cell growth and balance cave lava
status: planning
priority: 30
track: noita
depends: []
blocked-by: []
areas: [worldgen, materials]
---

## Why

Lava now seeds at heat 30000 and cools 1 per 4 turns (about 120000 turns), so generated cave lava stays molten and keeps spawning fire. The `--streaming` acting-cell peak was 225 of 256 and the "at most 2 times" growth wording in `docs/interfaces/world-streaming.md` is an upper bound, not a measurement.

## Scope

- Measure the real acting-cell growth ratio of generated lava on the `--streaming` path and correct `StreamedWorldContentBudgetTests` / `world-streaming.md`, or tighten how the generator places lava.
- Review cave lava placement against player/creature exposure and persistent fire near spawn.
- Decide (product call) whether lava should also cool on contact with cold materials such as stone or ice.
- Small test-only follow-ups: a `ResidentSimulation` lava-into-fire test, and an explicit fire-to-lava cell assertion in `PhasedScheduleBoundaryTests`.
- Out of scope: lighting cost of persistent lava (`lighting-lava-ray-cost`).

## Acceptance

- Measured growth ratio recorded; budget test and doc consistent with it; `SimBenchmark --streaming` passes with margin.
- Decision on cave lava balance and cold-contact cooling recorded in PLAN.md or the materials interface doc.

## Result

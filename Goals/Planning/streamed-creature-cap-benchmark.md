---
id: streamed-creature-cap-benchmark
title: Measure the streamed creature step at the live cap
status: planning
priority: 45
complexity: 3
track: noita
depends: [streamed-creature-simulation]
blocked-by: []
areas: [benchmarks, creature-ai]
group: world-streaming-creatures
runner: claude
---

## Why
The streaming benchmarks met at most 7 of the 162 live creatures allowed, so
the cost of the creature step at the cap is an estimate. Serves PLAN.md pillar 3
(Hostile caves) by keeping creature counts within a measured tick budget.

## Scope
- A `SimBenchmark` mode that fills the simulated region to the live cap and
  times the creature step.
- Non-goals: parallel creature stepping, changing the caps.

## Acceptance
- The mode reaches `maxLiveCreatures`, asserted by a test, and prints creature
  step p95 and p99 per tick and microseconds per creature.
- It passes or fails against a stated creature step budget, labelled local Mac
  only.

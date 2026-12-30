---
id: streamed-creature-cap-benchmark
title: Measure the streamed creature step at the live cap
status: todo
priority: 45
complexity: 4
epic: performance
depends: [streamed-creature-simulation]
blocked-by: []
areas: [benchmarks, creature-ai, streaming]
group: world-streaming-creatures
runner: claude
refinement-costs: 1.74
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.20
---

## Why
Crowded parts of the world must stay smooth. The streaming benchmarks met at
most 11 of the 162 live creatures allowed, measured with narrower rosters than
today's, and time the creature step only inside the whole tick, so the cost at
the cap is an estimate. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- One `SimBenchmark` mode that fills the simulated region to
  `StreamedCreatures.maxLiveCreatures` and times the creature step on its own.
- Natural spawns cannot be relied on to reach the cap, and `SimBenchmark` has
  no `@testable` import: add a `package` fill function.
- The creature mix is fixed and seeded and includes melee, ranged, flying and
  burrowing kinds. The mode tops the population up outside the timed window.
- Update the "Budget" paragraph of `docs/interfaces/world-streaming.md`.
- The timed creatures chase: the player stands where they detect it, territory
  members included, because chasing is the costly case. The mode reports how many
  of them chase.
- Non-goals: optimisation, parallel creature stepping, changing caps, digging
  (`creature-worm-cave-placement` measures it).

## Acceptance
- A test asserts that the fill reaches 162 living creatures. The test asserts
  no timing.
- The mode reports the minimum live count over the timed window, creature step
  p50, p95 and p99 per tick, and microseconds per creature.
- It prints FAIL when p95 exceeds 1,000 us per tick (the creature budget the
  doc assumes) and PASS otherwise, labelled local Mac only (not iPhone
  evidence), with the load average.
- A FAIL still completes the goal: `## Result` records the figures and names a
  follow-up optimisation goal.
- `## Result` says no showcase scenario was added because this is a performance
  measurement.

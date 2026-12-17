---
id: territorial-aggro-cost-measure
title: Measure the creature-pass cost and digging of territory-wide aggro
status: planning
priority: 40
complexity: 4
track: perf
depends: []
blocked-by: []
areas: [creature-ai]
runner: claude
---

## Why

`territorial-aggro` makes every member of a 192x192 territory chase a player
who is anywhere inside it, so a chaser can be far beyond its detection radius
for a long time, and a burrower member can dig toward a far player. Neither the
creature-pass cost nor the excavation was measured.

## Scope

- A seeded benchmark of a streamed run in which the player stands inside
  several full territories (4 members each, at least one burrower).
- Report creature-pass time per tick against the creature budget in
  `docs/interfaces/world-streaming.md` ("Budget"), and the number of cells the
  burrowers dig over a fixed tick window, compared with the same seed and the
  territory rule switched off.
- Measurement only: no behavior change. If a cap on aggro range or excavation
  is needed, the result names it as a separate goal.

## Acceptance

- `## Result` records the median and p95 creature-pass time per tick with and
  without the territory rule, and the dug-cell counts for both.
- The benchmark is repeatable from a seed and a documented command.
- If the pass stays within budget and digging is bounded, the goal ends with
  that evidence and no code change.

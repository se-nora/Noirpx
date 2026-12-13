---
id: corpse-decay-and-cell-budget
title: Measure accumulated remains cells and bound them if over budget
status: todo
priority: 55
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why
A death leaves up to 24 corpse, bone and fluid cells (`CreatureRemains.maxCellsPerDeath`,
`Sources/SimulationCore/Session/CreatureRemains.swift`). Corpse and bone have no decay rule, so
they last until burned, dissolved or blasted (PLAN.md, "Creature remains are cells" and the
risk entry "Creature remains have no budget of their own"). Whether this costs real tick time
in a long cave run is unmeasured. The project owner prefers a big world over exact replay, so
the goal measures first and adds a mechanism only if the PLAN.md game budget (p95 simulation
tick at most 8 ms) is at risk.

## Scope
1. Add a scripted long-run scenario (seeded, no fire; assumption: at least 200 kills over at
   least 20,000 ticks, the actual K and T recorded) as a benchmark or env-gated test. It records remains cell count and p95 tick time at the end, against the same run
   with remains disabled in the test harness. Write the numbers in the goal Result.
2. Decide from the numbers. Assumption stated for the delivery pass: the mechanism lands only
   if remains add at least 1 ms to p95 tick time or exceed 2000 live remains cells in the
   measured run; otherwise the goal closes with the measurement and updates the PLAN.md risk
   entry to cite it. The cell count is deterministic and decides alone when the timing is not
   resolvable: timing is taken as interleaved pairs with the load averages recorded, and a
   difference smaller than the spread between pairs counts as unresolved, not as under 1 ms.
3. If a mechanism lands, prefer deterministic decay through an existing material rule (corpse
   ages to ash after a fixed tick count) over a new per-chunk counter, and record it as a PLAN.md
   decision.
Out of scope: mass-death command truncation (documented in PLAN.md and unchanged), loot and
pickups, creature spawning.

## Acceptance
- The benchmark exists, runs from the documented command, and the Result holds kills, ticks,
  remains cell count, and p95 tick time with and without remains.
- Whatever the numbers are, PLAN.md states the outcome: either "no mechanism needed" with the
  measured figures, or the mechanism and its bound.
- If a mechanism lands: remains cell count over the same run stays at or below the stated
  bound, the same seed replays to an identical digest, and `SaveCodec.rulesVersion` is bumped
  with moved goldens re-recorded and the reason stated.

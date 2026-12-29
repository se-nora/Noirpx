---
id: cave-run-logic-cost
title: Split the cave run logic row into its parts and shrink the largest
status: planning
priority: 40
complexity: 6
track: perf
depends: [sim-parallel-post-passes]
blocked-by: []
areas: [sim-engine, entities]
runner: claude
---

## Why

`SimBenchmark --tick-passes` puts the `runLogic` row at 40.0% of the P50 tick on
`idle_cave` (315 µs) and 20.5% on `cave_run_512x256` (326 µs), four workers,
median of three runs on a heavily loaded local Mac (PLAN.md, "Serial share of a
phased tick"). It is the largest serial row on both cave scenes.

The row is everything `CaveRun.advance` does around the simulation tick: biome
hazards, character movement, the witch rig, creatures, pickups and player
vitals. Which of them costs the time is unmeasured.

## Scope

- Measure first: split the row by part, on the two cave scenes.
- Make the largest part cheaper on one thread if that is possible without a
  behavior change.
- If the creature pass dominates and stays expensive, sketch it on a schedule
  that does not depend on the worker count: input frozen after the material
  tick, fixed-size blocks of creatures cut by index, results applied in creature
  order. This changes what a creature sees of one that already moved in the same
  tick, so replays change. The owner ranks world size above exact replay; ask
  whether that covers this change before building it.
- When adding this goal's figures to PLAN.md, "Serial share of a phased tick",
  correct that section: the test build executes 0.4 to 4 percent more
  instructions (not "1 to 4"); the load averages before run 3 are in no
  retained file, so say they came from command output or drop them; and say
  that 665, 5586, 119289 and 109657 µs are per-scene medians of three
  `--phased` runs of the merge base `9bb35e956`.

Related and not a replacement: `creature-tick-material-closure-copy` checks one
suspected copy inside the creature tick, and `run-wrapper-per-tick-allocations`
removes allocations.

Non-goals: the simulation tick itself, the streamed run's own logic.

## Acceptance

- `## Result` lists each part of the row with its P50, P95 and share on both
  cave scenes, and the parts account for the row.
- The largest part is cheaper, shown by instructions retired on both scenes, or
  the Result says why it stays.
- `SimBenchmark --digest` matches `main` unless the owner approved a behavior
  change.
- A parallel version gives the same digests on 1, 2 and 4 workers.

## Result

Written at delivery.

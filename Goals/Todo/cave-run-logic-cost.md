---
id: cave-run-logic-cost
title: Split the cave run logic row and shrink its largest part
status: todo
priority: 42
complexity: 6
epic: performance
depends: [phased-benchmark-ab-comparison, run-wrapper-per-tick-allocations]
blocked-by: []
areas: [sim-engine, entities]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

PLAN.md, "Serial share of a phased tick": the `runLogic` row takes 40.0% of the
P50 tick on `idle_cave` (315 us) and 20.5% on `cave_run_512x256` (326 us). It is
the largest serial row on both. It covers everything `CaveRun.advance` does
around the simulation tick, so nobody knows which part costs the time. Much of
that code (creatures, witch rig, body splash, character movement, vitals) also
runs every tick in the continuous world, which is meant to replace Cave Run.

## Scope

First, split the row:

- Replace `TickPass.runLogic` (`Session/TickPass.swift`, reported from
  `Session/CaveRun.swift`) with: `runPrepare` (gold collection, owner body
  cells), `runHazards` (biome hazards and their damage), `runCharacter`
  (movement, witch rig, body splash, contact impulse), `runCreatures` (boss and
  creatures) and `runAftermath` (pickups, material contact, statuses, fall,
  level completion, player audio). `snapshotAssembly` stays. Every exit of
  `advance` still ends on a reported pass. `TickPassHookTests` and README.md
  follow.
- Record the parts with `SimBenchmark --tick-passes` on `idle_cave` and
  `cave_run_512x256` (instructions and wall time).

Then pick the target: the part with the most instructions among those the
continuous world shares (`runCharacter`, `runCreatures`, and the vitals in
`runAftermath`; `StreamedRun.advance` uses `CreatureTick`, `WitchBody`,
`BodySplash` and `PlayerVitals`). Cave-only work is not optimised, because Cave
Run is to be retired. Change the target only if it is at least 25% of the summed
parts on one of the two scenes; otherwise the goal ends with the measurement.

The change is single-threaded and gives the same results as today. A parallel
creature pass is not part of this goal: a creature can see another that already
moved in the same tick, so freezing that input changes the rules and replays. If
the figures show that only such a pass can help, add a goal file in
`Goals/Planning/` with the figures.

Keep rule, measured with `scripts/compare-simbenchmark.py` against the commit
that has the split but not the change: keep the change only when the target's
median instructions fall by at least 10% on both cave scenes, the fall is more
than the control's deviation, and no `--phased` instruction row fails. An
`undecidable` row is measured again with more rounds. Otherwise revert it.

While editing the PLAN.md section, correct three statements in it: a release
test build's binary executes 0.4 to 4 percent more instructions, not "1 to 4";
the load averages before run 3 are in no retained file, so say they come from
command output or drop them; 665, 5586, 119289 and 109657 us are per-scene
medians of three `--phased` runs of merge base 9bb35e956.

Out of scope: the simulation tick, the streamed run's own logic (streaming,
gold, sanctuary), the `materialAt` closure copy
(`creature-tick-material-closure-copy`), and the per-tick allocations of
`run-wrapper-per-tick-allocations`.

## Acceptance

- [ ] `--tick-passes` reports the five parts in place of `runLogic`, and
      `TickPassHookTests` covers the order, including a death tick and a
      completed level.
- [ ] `## Result` lists each part (P50, P95, share, instructions) on both cave
      scenes, before and after, with the load averages of the runs.
- [ ] `## Result` names the target part and shows the keep-rule comparison, or
      says why nothing was worth changing.
- [ ] `SimBenchmark --digest` output equals `main`'s, phased digests are equal
      on 1, 2 and 4 workers, and no scenario fingerprint or golden is
      re-recorded.
- [ ] `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass.
- [ ] A changed creature, character or vitals path passes the existing cave and
      streamed run tests unmodified.
- [ ] PLAN.md records the parts, the outcome and the three corrections.

---
id: phased-liquid-seam-bias
title: Remove the left drift of phased water at vertical chunk boundaries
status: todo
priority: 10
complexity: 8
track: sim-engine
depends: [sim-retire-scan-schedule]
blocked-by: []
areas: [sim-engine, sim-rules]
runner: claude
refinement-costs: 7.52
refinement-costs-architect: 2.11
refinement-costs-manager: 4.79
refinement-costs-po: 0.62
---

## Why

Water drifts left, most visibly across a vertical chunk boundary. The cause
below comes from reading the code; nothing was measured while refining.

- The material rules already pick left or right with a fair draw. The bias is
  in the visit order: `PhasedWorker.process()` always visits a unit's cells
  left to right. A free left edge lets a whole row move left in one tick, while
  a single hole inside a full row walks left (water goes right). Inside one
  tile the two effects mostly cancel.
- At every x that is a multiple of 64 the right tile (even tile x, phase 0 or
  2) acts before the left tile, against the scan. That makes a one-way valve:
  holes collect on the right of the boundary and water on the left.

`LiquidSymmetryTests.testWaterDisplacementSymmetryAcrossTileSeam` (pool x
-5...5, column dropped at x 0, seed 123) ends L=6, R=3 against a tolerance of 2
and is marked `XCTExpectFailure`. Over seeds 100 to 300 about 2% fail at x 0
(123, 157, 201, 261); none fail with the scene at x offset 16 or 32, where the
split still leans left (5/4 is the most common outcome).

Land this before the liquid goals that would otherwise be tuned on biased flow
(`material-horizontal-velocity`, `velocity-pressure-spread`,
`liquid-pressure-squirt`, `liquid-u-tube-leveling`).

## Scope

Make the visit order mirror-symmetric in law, as two independent fair bits that
are a pure function of state every replay and save already carries, so digests
stay equal for every worker count:

- A horizontal scan direction per tile row and cell row, shared by tiles side
  by side, applied in both iteration paths of `PhasedWorker.process()` (acting
  rows and full columns).
- An x order of the phases per tick: flip only the x colour bit of the phase
  loop in `Simulation` (0,1,2,3 or 1,0,3,2). The tile y order, bottom-up rows,
  unit sort, explosion ordinals and the reach of 4 stay as they are.
- The draws use `PhasedRandom` indices no cell draw uses. `ContactKey.phase`
  stays the execution step, not the colour.

Flipping only the scan or only the phases, or one shared bit, leaves a trap at
x 0 or x 32; keying on tick or row parity aliases with period-2 behaviour.

Both bits may be held for B ticks, because redrawing every tick turns hole
movement into a random walk and wide pools may level more slowly. Try B = 1, 4
and 8, and 16 only if all three miss the criteria; take the smallest B that
passes. With B > 1 the bits cannot come from the tick-start random state, which
advances every tick; if the schedule is then the same for every seed, the sweep
and drift tests also vary the start tick.

Measure before changing the order (baseline), then after, for each B tried.

Non-goals: no pressure, velocity or faster levelling; no change to tile size,
phase count, reach or liquid rules; no change to the fixed -x-first neighbour
lists in flame, reactive, ice, lava and gunpowder behaviour.

## Acceptance

- [ ] A committed sweep test runs seeds 100 to 300 of the displacement scene at
  x offsets 0, 16, 32, 64 and -64. At each offset the mean of L-R is within 3
  standard errors of zero. `## Result` gives mean and standard deviation per
  offset before and after, and the failure of this test on the old order (if
  the old order passes it, say so).
- [ ] A committed wide-pool test (mirror-symmetric start, at least 128 cells,
  spanning x -64, 0 and 64, fixed seed set) shows the mean horizontal drift of
  the water's centre of mass within 3 standard errors of zero; before and after
  are reported.
- [ ] `## Result` reports the out-of-tolerance count per offset before and
  after and calls out any increase (reported, not gated: symmetry removes the
  average lean, not the random spread).
- [ ] `LiquidSymmetryTests.swift` has no `XCTExpectFailure`. The seed 123 seam
  test stays if it passes; if it fails while the sweep passes, the sweep
  replaces it, with the reason in `## Result`. The non-seam test is unchanged,
  no tolerance is widened and no seed is swapped.
- [ ] Levelling: water heaped at the left end of a channel at least 128 cells
  wide, and mirrored at the right end, over at least 20 fixed seeds. "Level"
  means the left and right quarter mean heights differ by at most 1 cell; if
  baseline runs do not reach that, a looser threshold they do reach is fixed
  from the baseline before the fix is measured. A run not level at the cap (3x
  the faster baseline direction) counts as the cap. Each direction after the
  fix takes at most 1.5x the mean of the two baseline directions, asserted by a
  committed test (slow tier if needed); all four figures are reported.
- [ ] If no B meets the sweep, drift and levelling criteria together, no rule
  change is merged: the pass ends BLOCKED with lean and levelling time per B,
  for the project owner to weigh.
- [ ] A focused test shows both iteration paths visit cells in the same order,
  in both directions.
- [ ] Digests are equal for 1, 2 and 4 workers, the TSan phased replay gate is
  green, and observed reach is at most 4.
- [ ] `rulesVersion` moves from the current number to the next free one
  (including the hard-coded numbers in save tests, the save fixture, the docs
  and `PLAN.md`). The five script-recorded golden digests are re-recorded with
  `scripts/regenerate-golden-digests.sh`; the nine `phasedTable` lines are
  pinned by hand from the failing tests' output (the script copies them
  unchanged); scenario fingerprints are re-recorded with
  `CaptureComparison --record-fingerprints`. Every other moved test expectation
  is justified in `## Result` (likely from reading: `WorldTests`, `PitchTests`,
  `OilTests`, `ThermalStateTests` units per phase, `AudioContactPhasedTests`,
  `AudioSplashDetectionTests`).
- [ ] All 128 cave-spawn combinations run. The strict seed 34 pin in
  `CaveSpawnReplayTests` (`phased-spawn-landing-fire`) may now pass or fail
  differently: the cause is explained in `## Result`, the pin is removed if the
  case passes, and a newly failing combination is never pinned without its
  cause and a follow-up planning goal.
- [ ] The "Material pass schedule" text in `docs/interfaces/core-grid-commands.md`
  and `PLAN.md` states the new order.
- [ ] `SimBenchmark --phased` figures are recorded before and after.
- [ ] A showcase scenario pours water into a pool across x 0, with a test that
  the flow happens within its time box. QA gives the MP4 path and says what the
  frames show, including any surface jitter or sloshing.
- [ ] `## Result` names as unverified: iPhone tick cost and how the flow feels
  in live play.

## Result

(not started)

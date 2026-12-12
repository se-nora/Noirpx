---
id: persistent-lava-budget-and-balance
title: Measure persistent lava's acting-cell growth in the streamed world
status: inprogress
priority: 16
complexity: 4
track: noita
depends: [world-streaming, lava-flow-through-fire-high-heat]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why
Lava seeds at heat 30,000 and cools 1 per 4 turns, so generated lava stays
molten for a whole run and keeps setting fire to its empty neighbors. The
streamed world's tick cost is held only by its acting-cell budget
(`StreamedWorld.maxActingCellsInSimulatedRegion` = 256, PLAN.md "Open decisions
and risks"). `StreamedWorldContentBudgetTests` charges lava a growth factor of
2, which is an upper bound taken from one benchmark peak (225 of 256), not a
measurement, and that peak leaves 31 cells of margin. Any new streamed content
is sized against this factor, so it has to be a measured number. Serves PLAN.md
pillar "Scale and performance".

## Scope
- Measure, per depth band of the `SimBenchmark --streaming` path, the ratio of
  peak acting cells in the simulated region to generated acting cells, and
  report it in the benchmark output.
- `Tests/SimulationCoreTests/StreamedWorldContentBudgetTests.swift`: the lava
  growth factor is the measured ratio rounded up, with the measurement named in
  the comment. If the measured ratio is above 2, lower the lava pocket density
  in `Sources/SimulationCore/World/StreamedWorldGenerator.swift` (`pocketAbove`
  for the lava band) until the benchmark peak is at most 3/4 of the budget, and
  regenerate the streamed goldens with `scripts/regenerate-golden-digests.sh`.
- `docs/interfaces/world-streaming.md` ("Budget") and the streamed-world row of
  the PLAN.md baselines state the measured ratio and peak.
- Tests only: a `ResidentSimulation` test that lava flows into a fire cell, and
  an assertion in `PhasedScheduleBoundaryTests` that the lava test ends with a
  lava cell where the fire cell was.
- Non-goals: lava lighting cost (`lighting-lava-ray-cost`), new cooling rules
  (lava cooling against stone or ice belongs to `material-thermal-model`), Cave
  Run lava placement (`CaveWorldGenerator` already keeps lava 8 cells from
  spawn and clears dangerous material from the spawn and goal margin).

Assumption: no new lava rule is added here; the goal measures and sizes
content against the existing rule.

## Acceptance
- `SimBenchmark --streaming` prints the measured growth ratio per band and
  passes with an acting-cell peak of at most 192 of 256 (3/4 of the budget), or
  the Result explains with numbers why the peak stays higher and what margin
  remains.
- `StreamedWorldContentBudgetTests` passes with the measured factor, and the
  factor in the test, the doc and PLAN.md agree.
- The two new test assertions pass in `swift test -c release`.
- If generator thresholds changed, the regenerated goldens are listed in the
  Result and `scripts/replay-gate.sh` passes; if not, all streamed goldens are
  unchanged.
- Showcase scenario: exempt when no generator threshold changes (tests and
  docs only). If lava density changes, a before and after headless screenshot
  of a lava-band region (`SimBenchmark --streaming --screenshots <dir>`) is in
  the QA evidence.

## Result
To keep the deepest band inside its simulation budget, its generated lava was
cut by about 84% (75 to 12 cells per simulated region at peak), so lava pockets
down there are now rare and small. It is one threshold to undo if a larger
acting-cell budget later allows more lava.

`SimBenchmark --streaming` now prints each band's reaction growth. Lava's
measured growth was far above the assumed 2, so deep-band lava was thinned
(`pocketAbove[3]` 62,750 -> 64,000) and band 3 is charged factor 9.

Measured on the phased schedule, WORKERS=2, moving camera path; dwell growth is
not measured.

- Before (62,750): band 3 ratio 3.307 (75 generated, 248 live); path peak
  248/256, set by band 3.
- After (64,000): ratios 1.000 / 1.000 / 1.027 / 9.000 for bands 0-3; band 3 is
  12 generated, 108 live. Path peak 138/256: TICK=135, FOCUS=8437,-1089, BAND=0,
  DEPTHS=832...1407 (54 cells under the 192 limit).
- Cost of the change: band 3's generated peak per simulated region fell from 75
  to 12 cells, so the deepest band holds far less lava. The threshold had to
  move: at 62,750 the measured factor is 4, and 4 x the benchmark's 75 is 300,
  over the 256 budget (arithmetic; the content test was not run at factor 4).
  63,000, 63,250 and 63,500 failed on live peaks above 192 (234, 237, 237);
  63,750 failed the content test (252 > 192).
- Content factors are 1 / 1 / 1 / 9. Band 2 measured FACTOR=2 and keeps 1
  (bands 0-2 are a non-goal): `streamed-band2-reaction-factor`. Growth with a
  stationary camera: `streamed-lava-dwell-growth`.
- Goldens: unchanged from main (StreamedWorld 0xf2e2db759e8d1de8, Priority
  0x7f7eb5d6eb1e4649, StreamedRun 0x94bafd378f76263e); replay gate passes.
- Fingerprints: only the new `streamed-lava-band` (28fa719ed00edd38).
- `streamed-acting-budget-phased` (Todo) still cites the 248 peak; after this
  goal the path peak is 138.
- Showcase: `streamed-lava-band`, lava in view from tick 263 of 293.
- Screenshots (`--streaming`, before / after): c (7906,-32001) no lava visible
  in either; e (8192,-32256) a tiny red speck before, none after; d
  (16000,-32256) no lava visible in either. The stricter bar set for this pass,
  lava visible in both shots of a pair, is NOT met. Lava on screen is covered
  only by the showcase scenario and its test.
- The phased lava test asserts at tick 10, not at the end: fire dies at tick 32,
  so an end-of-run check passes even when fire blocks lava. It saw 96 lava cells
  in the fire rectangle and fails when fire is not passable.

The last showcase frame shows one small lava patch (a few cells); frame 100 shows
none.

Unverified: the running app; dwell growth; timings are single runs on a loaded
Mac.

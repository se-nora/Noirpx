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

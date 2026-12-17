---
id: streamed-acting-budget-phased
title: Re-derive the streamed acting-cell budget on the phased schedule
status: inprogress
priority: 15
complexity: 3
track: perf
depends: [sim-streamed-phased-schedule]
blocked-by: []
areas: [streaming, tests-infra]
runner: claude
---

## Why

`StreamedWorld.maxActingCellsInSimulatedRegion` = 256 is derived from 14.1 µs
per acting cell measured on the scan schedule (`cave_run_512x256`), but the
streamed world now runs only on the phased schedule at the host worker count.
On phased, the `SimBenchmark --streaming` peak is 248 of 256, so 8 cells
separate the run from an `ACTING_CEILING` failure, and every new streamed
content goal (`persistent-lava-budget-and-balance`,
`world-streaming-biome-content`, streamed creatures) is sized against a figure
that no longer describes the shipped schedule. Once `sim-retire-scan-schedule`
lands, the scan derivation can no longer be reproduced. Serves PLAN.md pillar
"Scale and performance" and the owner direction that a big world matters most.

## Scope

- Measure c_cell on the phased schedule at the host worker count (2): the
  largest p95 tick time per acting cell over the default cave scenes, from
  `SimBenchmark --phased` (Release), as the median of 5 runs, with the scan
  figures measured in the same session for comparison.
- Apply the existing formula `min(16,384, floor(5,000 µs / c_cell))` rounded
  down to a multiple of 256, and set
  `StreamedWorld.maxActingCellsInSimulatedRegion` to the result. The constant
  may stay at 256 if that is what the formula gives; never raise it beyond
  what the formula gives.
- Update the doc comment on the constant, `docs/interfaces/world-streaming.md`
  ("Budget"), and the PLAN.md streamed-world text and baseline rows so they
  name the phased measurement, the worker count, the machine and its load.
- If the constant changes, `StreamedWorldContentBudgetTests` and the
  benchmark ceiling tests follow it through the constant and need no literals.
- Non-goals: changing generator pocket thresholds or lava density
  (`persistent-lava-budget-and-balance`), removing scan
  (`sim-retire-scan-schedule`), device measurement, a per-worker-count budget.

## Acceptance

- The Result lists per-scene p95 and acting cells for phased (2 workers) and
  scan from one session, the derived c_cell, and the budget the formula gives.
- `StreamedWorld.maxActingCellsInSimulatedRegion`, its doc comment,
  world-streaming.md "Budget" and PLAN.md state the same number and name the
  phased schedule; a grep for "scan schedule" in those budget passages
  returns no hit.
- `SimBenchmark --streaming` and `--streaming-priority` pass with the new
  budget, and their printed ACTING_CELLS peak and margin are in the Result.
- Streamed goldens are unchanged (`scripts/replay-gate.sh`,
  `scripts/phased-replay-gate.sh` green); `scripts/checks.sh` is green.
- Showcase scenario: exempt (constant, docs and measurement only).

## Result

Written at delivery.

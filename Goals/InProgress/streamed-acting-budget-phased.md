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

Merge summary: `StreamedWorld.maxActingCellsInSimulatedRegion` goes from 256 to
3,328, derived on the phased schedule at 2 workers (`SimBenchmark --phased`,
median of 5 runs). The `--phased` result line now prints `ACTING_CELLS`. The
constant's doc comment, `docs/interfaces/world-streaming.md` ("Budget" and the
benchmark output notes), `docs/interfaces/liquid-flow-velocity.md` and PLAN.md
(streamed-world text, baseline rows, one new phased measurement row) state the
same number and name the phased schedule. The content-budget test bound
(3/4 of the budget) is now 2,496 cells.

Per-scene measurement (Release, 600 ticks, five whole runs each, P95 in µs):

| Schedule | Scene | ACTING_CELLS | P95 values | Median | c_s (µs/cell) | R_s |
| --- | --- | --- | --- | --- | --- | --- |
| phased, 2 workers | idle_cave | 309 | 351, 822, 892, 232, 448 | 448 | 1.45 | 3,448 |
| phased, 2 workers | cave_run_512x256 | 1,168 | 1,596, 2,881, 2,158, 670, 1,629 | 1,629 | 1.39 | 3,585 |
| scan (WORKERS=0), information only | idle_cave | 305 | 527, 631, 868, 432, 626 | 626 | 2.05 | 2,436 |
| scan (WORKERS=0), information only | cave_run_512x256 | 1,178 | 2,563, 2,600, 3,881, 1,463, 2,543 | 2,563 | 2.18 | 2,298 |

Formula: R_s = floor(5,000 µs / c_s). Phased R = min(R_s) = 3,448 (deciding
scene `idle_cave`), F = R rounded down to a multiple of 256 = 3,328, so
N = 3,328 (below the 16,384 cap). Scan would give R 2,298 and F 2,048.

Machine: Apple M3, 8 cores, macOS 27.2.1, 5 runs from 2026-12-17T07:08Z to
08:10Z, 1-minute load average 5.6 to 24 (start and end values per run in the
measurement log), normal priority (ps PRI 31, nice 0). ACTING_CELLS is sampled
at the final tick while P95 spans all 600 ticks.

The earlier figure of 14.1 µs per acting cell on scan is not reproduced: scan
measured in this same session gives about 2.2 µs per cell (idle_cave 2.05,
cave_run_512x256 2.18), so most of the rise from 256 to 3,328 comes from that
and not from the phased schedule alone; scan alone would give 2,048.

Streaming benchmarks with the new budget: `SimBenchmark --streaming` and
`--streaming-priority` both PASS with ACTING_CELLS peak 92 of 3,328 (margin
3,236). The goal text's "248 of 256" was stale: the actual peak is 92, so the
old margin was 164, not 8. `scripts/replay-gate.sh` (8 tests) and
`scripts/phased-replay-gate.sh` (8 replay tests) pass with no golden changes.

Caveats for the owner:
- The five P95 samples of one scene vary 3 to 4 times under the machine load,
  and N follows the goal's median rule. The largest sample of each scene would
  give R 1,732 and F 1,536.
- Host wall-clock under load on a general-purpose Mac, not iPhone evidence;
  the tick gate itself is judged in retired instructions.
- The budget is a ceiling for content: the worst sampled 9 x 9-chunk region
  after the reaction factor must stay under 3/4 of it (2,496), and today the
  largest band peak is 92, so raising the budget does not by itself add
  content.
- `Goals/Todo/streamed-lava-dwell-growth.md` still says "192 of 256"; it
  assumes N = 256 and was not edited.

Showcase scenario: exempt (constant, docs, measurement only)

Unverified:
- iPhone or other device behavior at the new budget.
- The retired-instruction tick gate with content that fills the larger budget
  (no content does yet; peak is 92 cells).
- Wall-clock noise: no rerun at idle load, so the 3 to 4 times sample spread
  is unresolved.
- QA status: to be filled by later stages.

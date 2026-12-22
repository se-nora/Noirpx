---
id: streamed-tick-time-regression
title: Find and fix the streamed scene tick-time regression
status: inprogress
priority: 20
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`SimBenchmark --snapshot-churn` (app retention, so the tick includes the
publish) shows the streamed scene's median tick time rising between two points
on `main`. With the `SimBenchmark` of `74db414c0` overlaid on both trees:

| Arm | Streamed median tick | Cave median tick |
|---|---|---|
| `bbb49d84` (the 0.313.0 merge) | 156,583 ns | 212,000 ns |
| `64d80e7e7` (`main` before publish-path-allocations) | 194,416 ns | 218,709 ns |

That is +24% on the streamed scene and +3% on the cave. Against `74db414c0`
alone the streamed median is 161,042 ns, so the rise is +20.7%.

All figures were taken at a machine load of 3.2 to 3.8, so none of them is
idle-CPU evidence. The streamed scene's `dirtyPerTick` differs between the arms
(1.00 against 2.00), so the scene itself changed between them and part of the
rise may be a different workload, not slower code. 101 files under
`Sources/SimulationCore` differ between the two commits; the range has not been
bisected.

## Scope

- Use one `SimBenchmark` source on every arm (overlay the same
  `Sources/SimBenchmark` on each checkout) so the harness is not a variable.
- Bisect the range on an idle CPU. First decide whether the `dirtyPerTick`
  difference is a scene change (worldgen, streaming or rule changes that alter
  how much the scene touches) or a per-tick cost change at equal work; compare
  time per dirty chunk as well as time per tick.
- Name the commit or commits that move the figure and either fix the cost or
  record why the extra work is intended.

## Acceptance

- At least 3 alternating runs per arm (A, B, A, B, A, B), with the machine load
  recorded for each run.
- The Result names the commit or commits behind the change in the streamed
  median tick, with the before and after figures and `dirtyPerTick` for each.
- A regression over 10% is fixed, or accepted by the owner in writing in the
  Result; a figure inside 10% is recorded as noise with the run-to-run spread.
- `SimBenchmark --digest` is unchanged and no replay golden is re-recorded.
- The cave scene's median tick is reported alongside and is not worse than the
  `bbb49d84` arm by more than 10%.

## Out of scope

- Per-tick allocation work (`run-wrapper-per-tick-allocations`,
  `snapshot-dictionary-copy-floor`).
- Device timing; local Release numbers are not iPhone evidence.

## Result

Written at delivery.

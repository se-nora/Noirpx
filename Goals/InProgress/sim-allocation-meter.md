---
id: sim-allocation-meter
title: Allocation meter for the simulation tick in SimBenchmark
status: inprogress
priority: 41
complexity: 4
runner: claude
track: perf
depends: []
blocked-by: []
areas: [sim-engine, tests-infra]
---

## Why
The allocation goals (`sim-scratch-buffers`, `sim-thermal-transfers-inline`, `sim-destinations-in-scratch`, `sim-explosion-queue-ring`) each claim to remove heap allocations from `Simulation.advance`, and nothing in the repository counts them: no test and no `SimBenchmark` mode reports allocations. Their old acceptance bar ("P95 <= 3.5 us") does not match measured ticks, which run from hundreds to thousands of microseconds. A meter that prints allocations per tick gives those goals an observable acceptance and gives PLAN.md a baseline.

## Scope
- A `SimBenchmark` mode (a new flag next to `--digest`, `--phased`, `--streaming`) that advances each benchmark scene for a fixed number of ticks after a warm-up and prints, per scene and per schedule (scan, phased with 1 and 4 workers), the heap allocations per tick (mean and max).
- The counting mechanism lives in the benchmark executable or a test support target, never in `SimulationCore`: the core stays free of platform and measurement code. The delivery pass picks the mechanism available on macOS without a new dependency and records the choice and its blind spots in the Result.
- Scenes: the three `--phased` scenes (`PhasedBenchmark.swift:70-72`) plus the cave scenes the benchmark already knows.
- The output is machine-readable enough to diff two runs (one line per scene and schedule).
- The baseline table on current `main` is recorded in PLAN.md next to the tick-time tables.

Non-goals: removing any allocation, a zero-allocation gate in `scripts/checks.sh` (it becomes possible only once the allocation goals land), Instruments runs, iPhone measurement.

## Acceptance
- [ ] The new `SimBenchmark` mode prints one line per scene and schedule with allocations per tick, and two consecutive runs print identical counts (the meter is deterministic, or the Result states the measured spread and why).
- [ ] A test proves the meter counts: a closure that makes a known number of array allocations is reported with that number, and an empty closure with zero.
- [ ] `grep -rn` shows no measurement code under `Sources/SimulationCore`.
- [ ] The baseline table is in PLAN.md and the README or build notes name the command.
- [ ] `SimBenchmark --digest` output is unchanged.
- [ ] No showcase scenario: tooling.

## Result

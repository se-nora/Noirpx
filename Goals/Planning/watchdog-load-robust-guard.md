---
id: watchdog-load-robust-guard
title: Make the fire-over-oil watchdog a load- and machine-robust guard
status: planning
priority: 20
complexity: 4
track: perf
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

`fire-oil-watchdog-baseline` found no slowdown under the noise rule: main
(`7315cbea`) against 0.75.1 (`f70c3a99`), on interleaved runs on a shared
machine with uncontrolled ambient load. The isolated printed `FireOverOil` CPU
medians are 65652 ms for MAIN and 93621 ms for BASE (ratio 0.70, ranges
overlap, HIGH SPREAD). See `docs/fire-oil-watchdog-baseline.md`.

The guard still fails. On that local M3, every one of the 16 runs printed more
than the 45 000 ms budget, at both commits and in every arm. The load
comparison:

| commit | loaded / unloaded (8 `yes` loops) | parallel / isolated |
|---|---|---|
| BASE | 1.08 | 1.04 |
| MAIN | 0.98 | 0.82 |

Contention multiplied wall time by about 3.2-4.0× at BASE and about 2.8-2.9×
at MAIN, while the printed thread CPU time moved by -2 % to +8 % against
unloaded medians that had a 23-31 % spread at ambient load. For context, 2026-12-04 measured 41.6 s isolated and 51.3 s in the
parallel suite, and the 0.75.1 delivery notes record about 24 s. The same
commits now measure 54-102 s on this Mac.

The cause of the 2-4× gap versus the 0.75.1 record is unmeasured. Candidates
are toolchain or OS change, core placement or clock frequency under ambient
load, and the absolute cost of the scenario. The guard choice should follow a
cause check (for example measuring with the test thread observed or pinned on
P-cores, or on a quiet machine), or the guard must be robust to both a
core-placement cause and a toolchain or absolute-cost cause.

## Candidate guards

- (a) Assert deterministic work instead of time: burnout reached and the
  active-cell or operation count after 10 000 ticks. Keep only a generous CPU
  ceiling as a runaway backstop.
- (b) A relative threshold: compare the tick loop's CPU time with an
  in-process calibration loop measured on the same thread, intended to cancel
  out core type and frequency (unverified).
- (c) A serialized perf tier outside `--parallel`, so the guard never shares
  workers with the suite.

## Open decision (owner: Nora)

Changing the `45_000` ms literal (re-budgeting) is a separate decision, not
part of this proposal. The refinement pass should ask which candidate guard to
specify and whether the absolute ceiling stays.

## Acceptance

- A draft that the refinement pass turns into a Todo goal. It names one guard
  design from the candidates above, the files it touches
  (`Tests/SimulationCoreTests/HeadlessWatchdogTests.swift` and, for (c),
  `scripts/checks.sh`), and how a deliberately slowed or runaway tick is shown
  to still fail.

## Result

Written at delivery: merge summary and unverified dimensions.

---
id: fire-oil-watchdog-cost-cause
title: Explain the variance of the 10 000-tick watchdog CPU times and state a bound that holds
status: inprogress
priority: 12
complexity: 4
track: perf
depends: [slow-tier-failures]
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`testTenThousandTicksFireOverOilCompletes`
(`Tests/SimulationCoreTests/HeadlessWatchdogTests.swift`, slow tier) asserts
that 10 000 ticks cost under 45 000 ms of thread CPU time. The same test
measures about 16 s when run alone, about 45 s inside a parallel slow-tier
run, 67 to 69 s when the process runs at background priority, and 54 to 102 s
in `docs/fire-oil-watchdog-baseline.md`, whose verdict is "cause not found".
Thread CPU time should not grow with load the way wall time does, so either
the work differs between runs or the thread runs on efficiency cores, where
the same work costs several times more CPU time. The idle-cave 10 000-tick
test in the same file shows the same pattern (about 8 s alone, over 60 s under
load).

This matters for the merge gate: `merge-checks-run-all` makes every merge run
the slow tier, and a CPU budget that fails by scheduling class makes that gate
red without a code defect. The bound can only be set correctly once the cause
is measured.

## Scope

Measurement and documentation only.

- For the fire-over-oil scene and the idle-cave scene, measure thread CPU time
  of the 10 000-tick run under: default priority alone, default priority with
  the other suites running in parallel, and background priority (for example
  `taskpolicy -b`). At most three slow runs per scene and condition.
- Establish whether the work is the same in each condition: tick count,
  digest at the end, active-chunk count and count of oil cells acting at tick
  1000 and tick 10 000. Equal work with different CPU time points to core
  placement; different work is a simulation finding.
- Name the dominant steady-state cost of the fire-over-oil scene (which pass,
  how many active chunks) from a time profile or the existing phase timers.
- Record conditions, numbers and conclusion in
  `docs/fire-oil-watchdog-baseline.md`, rewritten as a present-tense statement
  of the cause, the measured ranges per condition and how to reproduce them
  with `scripts/measure-fire-oil-watchdog.sh` (extend the script if it lacks a
  condition).
- State whether a fixed 45 000 ms CPU bound can hold on efficiency cores, and
  file the resulting change as a new Planning goal: a bound in a
  load-independent unit (ticks completed, work counters) or a pinned
  scheduling class for the test.
- Files: `docs/fire-oil-watchdog-baseline.md`,
  `scripts/measure-fire-oil-watchdog.sh`.

Non-goals: changing any test, bound or tier; engine optimisation; the two
streamed-descent wall-clock budgets (reported by `slow-tier-failures`).

Showcase: exempt (measurement and docs only).

## Acceptance

- `docs/fire-oil-watchdog-baseline.md` states one cause for the spread with
  the numbers that support it (CPU time per condition for both scenes, and the
  equal-work evidence), or states which hypotheses the measurements exclude
  and what single measurement is still missing.
- The doc states the highest CPU time observed per condition and whether the
  45 000 ms bound holds in each.
- `sh scripts/measure-fire-oil-watchdog.sh` reproduces each condition named in
  the doc.
- A Planning goal for the bound change exists and cites the doc, or `## Result`
  states with numbers why no change is needed.
- No file under `Sources/` or `Tests/` changes.

## Result

**Merge summary**: Measurement and documentation only; no file under `Sources/`
or `Tests/` changes. `scripts/measure-fire-oil-watchdog.sh` runs a probe in a
copy of the tree and records thread CPU time, core placement, priority, load and
work counters per condition; `docs/fire-oil-watchdog-baseline.md` reports the
result. The spread between conditions comes from core placement and clock rate:
the work is equal (same digests and counters, instructions within 0.24 %).
Fire over oil: 20 392 ms at default priority, 26 093 ms with the full suite in
parallel, 52 954 ms at background priority, where the 45 000 ms bound fails.
Idle cave: 3 417, 4 993 and 10 113 ms, all within the bound. The bound change is
`watchdog-cpu-bound-change` (`Goals/Planning/`).

No showcase scenario: measurement and docs only.

**Unverified dimensions**:
- One run per condition and scene; spread inside a condition is not measured.
- No run was `alone`: each saw another test or build process on the machine.
- One local Mac only; other Macs, iPhone and CI are not verified.
- The earlier higher figures (up to 101.6 s for fire over oil, over 60 s for the
  idle cave) are not reproduced or explained.
- The profile is a separate 5000-tick run, not one of the timed runs.
- The parallel figures cover only the opening part of the suite run (about the
  first 11 s for the idle cave and 60 s for fire over oil, of 222 s).
- Nothing is measured on `main` after `6fdbe3c2`, where later commits change
  `Sources/`, `Simulation.swift` included.

**Process note**: the delivery pass's `checks.sh --quick` ran the default-tier
idle watchdog test (`testTenThousandTicksIdleCaveCompletes`) once more in full
(10.2 s wall). That run is outside the measurement budget and no reported figure
comes from it.

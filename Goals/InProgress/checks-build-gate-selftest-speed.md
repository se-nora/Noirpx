---
id: checks-build-gate-selftest-speed
title: Cut the checks build gate self-test runtime
status: inprogress
priority: 5
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`scripts/test-checks-build-gate.sh` runs in every `checks.sh` mode (`--quick`,
`--full`, `--ios`: `scripts/checks.sh` lines 241, 259 and 318) and its header
puts it at about 110 s. Every delivery gate and every merge re-run pays that
time, and its cases depend on wall-clock limits, so a host running at
background priority risks a false failure. Faster, load-tolerant checks serve
the delivery loop (PLAN.md performance and verification discipline).

## Scope

- `scripts/test-checks-build-gate.sh` only (and its header line that states the
  runtime). First take the per-case wall time of the current script (its cases
  are T-, S-, M- and other numbered cases; the signal cases S1-S4 at lines
  374-377 are the long ones) and print it in the report.
- Shorten the run without dropping a case: run independent cases in parallel,
  each on its own copy of the throwaway worktree (a case that writes
  `<build>.gate-failed` or a shared `pgid`/`pids` file needs its own `work`
  directory), and/or lower the limits and queue length the cases use while the
  queue stays longer than the limit.
- Replace a fixed sleep with a wait on the event it stands for where the case
  allows, so the verdict does not depend on wall-clock margins.
- Non-goals: `scripts/checks.sh` behavior, `scripts/build-limit.py`, any other
  self-test.

## Acceptance

- Every case name and every `expect`/assertion that exists before the change
  still runs: the report lists the case names before and after and the two
  lists are equal.
- The self-test's wall time at default priority is at most half the baseline
  taken in Scope; both figures are in `## Result`.
- `sh scripts/test-checks-build-gate.sh` passes three times in a row while
  another CPU-saturating build or `taskpolicy -b` run is going on the same
  host (command and load average recorded in `## Result`).
- Run against the `checks.sh` from before `checks-build-hang-guard` (git
  history of `scripts/checks.sh`), the self-test still fails on the same cases
  as before the change.

## Result

Written at delivery.

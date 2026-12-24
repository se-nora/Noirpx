---
id: checks-build-gate-selftest-saturated-pass
title: The build gate self-test passes three saturated background-priority runs
status: inprogress
priority: 6
complexity: 3
track: infra
depends: [checks-build-gate-selftest-case-i-starvation, checks-build-gate-selftest-saturated-calibration, checks-build-gate-selftest-saturated-runs]
blocked-by: []
areas: [tests-infra]
group: checks-build-gate-selftest-saturated-pass
---

## Owner decision (2026-12-23)

Nora granted the delivering runner `taskpolicy -b` and `yes` for this measurement. The saturated
runs are checks-build-gate-selftest-saturated-runs.

## Why

A busy delivery host (background priority, all CPUs loaded) can fail the merge
gate's self-test `scripts/test-checks-build-gate.sh` falsely.
`checks-build-gate-selftest-bg-saturated` made its waits extend with the
measured slowdown, but its one saturated run still failed: T2, R1 and S1 on a
slow process table (fixed by `kill-trees-slow-process-table`, 0.330.1), and
case I on the 15 s limit under test. This umbrella ends when the self-test
passes saturated.

## Scope

No code changes live in this parent; delivery is the merge of its two
sub-goals, in order:

- `checks-build-gate-selftest-case-i-starvation`: cheap reproductions of case
  I's failure, its measured cause, and the fix.
- `checks-build-gate-selftest-saturated-calibration` (after the first):
  calibrate `pace_unit_ms` / `pace_cap` from measurement and run three
  saturated passes.

Non-goals: raising any limit under test (`NOIRPX_CHECKS_BUILD_LIMIT=15`, the
20 s queue), or any change outside `scripts/test-checks-build-gate.sh`
(and scratch measurement scripts in `.goal/`).

## Acceptance

- [ ] `checks-build-gate-selftest-case-i-starvation` merged
- [ ] `checks-build-gate-selftest-saturated-calibration` merged
- [ ] The `## Result` of the calibration goal records the three saturated runs
      (command, load, priority, wall times), or names what still fails and why;
      the umbrella's own `## Result` repeats that verdict in one paragraph.
- [ ] At default priority the wall time is at or under 25 s, and the 21 case
      names and the failing set against `git show 8d87a2d6^:scripts/checks.sh`
      are unchanged.

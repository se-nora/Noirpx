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

## Result

Partial: three consecutive saturated passes are **unverified**. The umbrella
closes under its third acceptance item, not because the title was achieved.
The runs are recorded in `checks-build-gate-selftest-saturated-runs`. With 8 `yes` on 8 CPUs and `taskpolicy -b sh
scripts/test-checks-build-gate.sh` (PRI 4), the first full run (1-minute load
7.5 before, 80.1 peak, 4158 s) failed 7 of 21 cases: T2, T3, R1, R2, C1, C2 and
S1. The second, after the 60 s wait cap was raised to factor 45 (load 6.0
before, 27.9 peak, 219 s), passed, at too low a load to show those failures
fixed. The causes are unproven hypotheses: in T2, T3, R1, R2 and C1 the limit
under test fired on a healthy step of a starved host, or before the hang
stand-in was ready; C2's wait cap was too low (changed, not retried at that
load); S1 left a sleeper alive, likely through the `kill_trees` fallback. Also
unverified: `pace_unit_ms`, whether cap 45 suffices, the M3 drain under load,
the cause of the original case I failure, and where the first T2-only run was
stuck until the machine rebooted. At default priority the self-test passed in
24 s at load 6.25 (PRI 31) with 21 case names and the same 36 failing lines
against `8d87a2d6^:scripts/checks.sh`, measured at 08e2f1ace (82a582b11 on
`main`); the self-test and the four files it tests are unchanged since.
Follow-ups: `checks-build-gate-selftest-saturated-residual` and
`kill-trees-fallback-survivor`. The residual goal asks for this umbrella to
depend on it; that was not done, so the umbrella closes while the failures above
are open.

No showcase scenario: goal records only.

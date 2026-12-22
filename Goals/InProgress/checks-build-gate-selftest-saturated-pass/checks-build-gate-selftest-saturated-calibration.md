---
id: checks-build-gate-selftest-saturated-calibration
title: Calibrate the build gate self-test's slowdown constants and run it saturated three times
status: inprogress
priority: 6
complexity: 8
track: infra
depends: [checks-build-gate-selftest-case-i-starvation]
blocked-by: []
areas: [tests-infra]
runner: claude
group: checks-build-gate-selftest-saturated-pass
---

## Why

`pace_unit_ms` 150 and `pace_cap` 29 (`scripts/test-checks-build-gate.sh`
~277-280) were never calibrated: the one saturated run that would have
calibrated them was aborted, and it logged a T2 await of 2119 s, above
60 x 29 = 1740 s, so the cap may be too low at peak load. The cap's only
principled bound is that the longest wait stays under the fake sleeper's
3600 s: a per-wait cap of floor(3599 / base) (59 for a 60 s base, 29 for case
I's 120 s) fits that, rather than one global 29.

## Scope

All in `scripts/test-checks-build-gate.sh` (scratch scripts under `.goal/`,
not committed). The limits under test and the 21 cases stay as they are.

1. **Instrument the waits.** For every extended wait (`pace_wait`, ~317-334)
   log the probe's milliseconds, the factor chosen, and how long the condition
   then actually took, so a run produces a table of probe against reality.
2. **Calibrate from cheaper runs.** The bound of the project rules is three
   runs of the same slow test, so the three acceptance runs below are also the
   calibration samples; anything before them uses subsets (T2-only and I-only,
   the longest await and the limit case) under the same load. Record, for each
   run: the 1-minute load before it, the command, the priority of the
   self-test and of the `yes` processes (`ps -o pri`; started from a
   background-priority session they may inherit PRI 4, unlike the PRI 31 of the
   earlier run), peak load and wall time.
3. **Set the constants from the table**, with the longest wait kept below
   3600 s (consider the per-wait cap above). Do not raise the limit under test
   or a queue length.
4. **The acceptance runs.** `taskpolicy -b sh scripts/test-checks-build-gate.sh`
   three times in a row while 8 copies of `yes > /dev/null` run on 8 CPUs. A
   run costs about 70 minutes: start it in the background with
   `timeout: 7200000`, output under `.goal/`. Never rerun an unchanged failing
   run: a failure is answered with a change and a stated hypothesis, and a
   fourth identical run is not made. Stop every `yes` started, by PID.

Set the delivery outcome before the runs: the goal delivers on the green fast
tier even if the saturated passes cannot be shown, with the failing lines and
the per-wait table in `## Result` as unverified dimensions and a named
follow-up Planning goal.

## Carried over from case-i-starvation

That goal hardened case I without a saturated run: `taskpolicy -b` was refused
in the claude runner, so this goal needs a runner or permission that allows it.
In the I-only runs, log case I's largest gap between wait marks, and add a retry
of case I only if a gap reaches 15 s. The 25 s wall time of acceptance item 4
needs a stated host load or a comparison against main: the unchanged main
self-test took 30 s at load 10 to 16.

## Acceptance

1. Either three consecutive saturated passes (command, 1-minute load before
   each, priorities, wall times in `## Result`), or the table of probe against
   actual wait per extended wait plus the lines that still fail, with the
   constants justified by that table, delivered as an explicit partial with a
   follow-up goal.
2. The harness's longest possible wait is stated and below 3600 s.
3. No limit under test or queue length is raised.
4. At default priority the wall time stays at or under 25 s; the 21 case names
   and the failing set against `git show 8d87a2d6^:scripts/checks.sh` are
   unchanged; `scripts/checks.sh <worktree> --quick` passes.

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

## Result

Partial: saturated passes not run (0 of 3). The runner refused both
`taskpolicy -b true` and `yes | head -1`, so no run was made under the load the
goal asks for. Follow-up: `checks-build-gate-selftest-saturated-runs`
(planning, waits for the owner's permission for those two commands).

What shipped in `scripts/test-checks-build-gate.sh`: a completion line for
every extended wait (met or timed out);
`NOIRPX_SELFTEST_WAIT_LOG=<absolute path>`, which records a row for every wait;
case I's largest gap between wait marks; comments and a final line that say the
slowdown constants are uncalibrated under saturation.

Probe against actual wait, one measured run at default priority (PRI 31),
2026-12-23T00:38:37, load 6.59 12.60 18.66, command
`NOIRPX_SELFTEST_WAIT_LOG="$PWD/.goal/waits.tsv" sh scripts/test-checks-build-gate.sh`.
No wait was extended. This does not calibrate anything for a saturated host.

| case | wait | base_s | probe_ms | probe_at | factor | actual_s | outcome |
|---|---|---|---|---|---|---|---|
| C2 | exited | 60 | 66 | end | 1 | 6 | met |
| S1 | hang_seen | 30 | 54 | end | 1 | 1 | met |
| S1 | exited | 30 | 62 | end | 1 | 0 | met |
| S1 | none_alive | 30 | 63 | end | 1 | 0 | met |
| S2 | hang_seen | 30 | 46 | end | 1 | 1 | met |
| M3 | exited | 60 | 57 | end | 1 | 9 | met |
| C1 | exited | 60 | 62 | end | 1 | 9 | met |
| S2 | exited | 30 | 58 | end | 1 | 0 | met |
| C1 | none_alive | 10 | 56 | end | 1 | 0 | met |
| S2 | none_alive | 30 | 46 | end | 1 | 0 | met |
| S3 | hang_seen | 30 | 55 | end | 1 | 1 | met |
| S3 | exited | 30 | 54 | end | 1 | 0 | met |
| S3 | none_alive | 30 | 40 | end | 1 | 0 | met |
| S4 | hang_seen | 30 | 38 | end | 1 | 0 | met |
| S4 | exited | 30 | 45 | end | 1 | 0 | met |
| S4 | none_alive | 30 | 44 | end | 1 | 0 | met |
| R1 | exited | 60 | 54 | end | 1 | 14 | met |
| R1 | none_alive | 10 | 59 | end | 1 | 0 | met |
| R2 | exited | 60 | 56 | end | 1 | 15 | met |
| P1 | exited | 60 | 42 | end | 1 | 2 | met |
| R2 | none_alive | 10 | 52 | end | 1 | 0 | met |
| T3 | exited | 60 | 45 | end | 1 | 16 | met |
| P2 | exited | 60 | 44 | end | 1 | 0 | met |
| T3 | none_alive | 10 | 61 | end | 1 | 0 | met |
| T2 | exited | 60 | 61 | end | 1 | 17 | met |
| T2 | none_alive | 10 | 70 | end | 1 | 0 | met |
| M1 | exited | 60 | 63 | end | 1 | 1 | met |
| M2 | exited | 60 | 44 | end | 1 | 1 | met |
| M4 | exited | 60 | 45 | end | 1 | 1 | met |
| W1 | exited | 60 | 45 | end | 1 | 1 | met |
| W2 | exited | 60 | 53 | end | 1 | 0 | met |
| I | exited | 120 | 38 | end | 1 | 24 | met |
| W3 | exited | 60 | 64 | end | 1 | 1 | met |
| W4 | exited | 60 | 35 | end | 1 | 0 | met |

Constants, none changed:

- `pace_unit_ms` 150: unchanged, uncalibrated.
- `pace_cap` 29 for the 120 s wait: structural bound (30 would allow 3600 s or
  more). For the 60, 30 and 10 s waits: unchanged, uncalibrated.
- Probe at most 3 rounds of 3 starts of 10 s, 90 s: structural bound.
- The per-wait cap floor(3599 / base) is not used: it ignores probe time and
  waits that add up within one case.
- The cap does not cover the 2119 s T2 await seen earlier (60 x 29 = 1740 s; it
  would need factor 36). The probe reading during that await was not recorded,
  and a later saturated run with peak load 141 had no await time out at 29 (its
  T2, R1 and S1 process-exit waits did fail at 29), so the evidence conflicts.

Longest possible waits, all below 3600 s: single wait 3574 s (case I: 3480 s
bound, about 4 s of polling, 90 s probe); base 60: 1867 s; base 30: 1027 s;
base 10: about 496 s. Waits that add up within one case: S1-S4 at most 3081 s;
T2, T3, R1, R2, C1 at most 2368 s. These assume `python3`, `date` and `sleep`
start promptly.

Verified:

- Forced extension on a scratch copy running only T2 and I (unit 1, cap 8,
  await bases lowered to 10 s and 1 s): met and timed-out lines print, and the
  timed-out wait still fails its case.
- A scratch mutant of `build-limit.py` that ignores the wait mark fails case I
  only.
- Against `git show 8d87a2d6^:scripts/checks.sh`, main's and this branch's
  self-test report the same 36 failures, line for line.
- The 21 case names and the limits under test are unchanged.
- `scripts/checks.sh <worktree> --quick`: PASS (4340 tests passed, 49 skipped,
  0 warnings, self-test 27 s).
- Case I's largest gap between wait marks: 211 to 579 ms in three passing
  runs, far below 15 s, so no retry was added.

Unverified:

- Anything under saturation: the three passes, the constants, and whether the
  cap is high enough at peak load. No case failed in the default-priority runs;
  the failures seen in earlier saturated runs are historical and were not
  observed in this pass.
- The 25 s wall time of acceptance item 4 was not met as written: branch 26 s
  (load 11.31 before, 14.39 after), main 27 s (load 5.33 before, 11.43 after),
  one run each.
- The gap is measured between wait marks only: case I's `ios` and `swift` calls
  do not queue, so their start-up gaps are not recorded.

Also shipped, after the first delivery attempt: one assertion in
`ScenarioCaptureTests/testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits`.
The first `merge-goal.sh --checks full` run failed on that test only (1 failed,
4383 passed, 5 skipped; "Expected failure ... none recorded" after 2.887 s), so
the steps after the unit tests (snapshot churn, further self-tests, hosted
tests) did not run in that attempt. Sending SIGKILL to the test's ffmpeg stub
by hand before the 5 s stall limit gives the same log, so something outside the
test most likely killed the stub. The sender was not found: this is not a fix
and the test can fail this way again. The assertion makes an end before 5 s say
so; a kill after 5 s but before a late watchdog tick still reports only "none
recorded". Follow-up: `scenario-capture-watchdog-outside-sigkill`.

No showcase scenario: shell test harness and one test assertion, nothing visible
or behavioral.

For the integrator or owner: add `checks-build-gate-selftest-saturated-runs` to
the `depends` of `checks-build-gate-selftest-saturated-pass`. Without that, the
umbrella goal can start as soon as this one merges, with no saturated pass made.
This pass may not edit that file.

Question for the owner: may a delivering runner use `taskpolicy -b` and `yes`
for the saturated measurement? Without a yes, the follow-up stays blocked.

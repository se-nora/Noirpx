---
id: checks-build-gate-selftest-saturated-runs
title: Calibrate the build gate self-test under saturation and pass it three times
status: inprogress
priority: 6
complexity: 6
track: infra
depends: [checks-build-gate-selftest-saturated-calibration]
blocked-by: []
areas: [tests-infra]
runner: claude
group: checks-build-gate-selftest-saturated-pass
---

## Why

`pace_unit_ms` and `pace_cap` in `scripts/test-checks-build-gate.sh` were never
calibrated under saturation. The pass that instrumented the waits ran in a
runner that refused `taskpolicy -b true` and `yes`, so it made none of the
saturated runs.

## Scope

All in `scripts/test-checks-build-gate.sh`; its measurement mode
(`NOIRPX_SELFTEST_WAIT_LOG=<absolute path>`) records probe against actual time
for every wait. A measured run's wall time is not evidence: take wall times from
runs without the log.

Earlier evidence on the cap conflicts: one T2 await took 2119 s, which a 60 s
base covers only at factor 36, while a later saturated run at peak load 141 had
no await time out at 29. A comment beside the case I wait ties its 120 s to the
fake sleeper's 3600 s although case I runs no sleeper; correct it.

- Run T2-only and I-only subsets first, with measurement mode on, under 8
  copies of `yes > /dev/null` on 8 CPUs.
- Log case I's largest gap between wait marks, and add a retry of case I only
  if a gap reaches 15 s.
- Set the unit and caps from the saturated table.
- Then run `taskpolicy -b sh scripts/test-checks-build-gate.sh` three times in
  a row under the same load, about 70 minutes each, started in the background
  with `timeout: 7200000`. Record the 1-minute load before each run, the
  priority of the self-test and of the `yes` processes, peak load and wall time.
  Stop every `yes` started, by PID.
- Never rerun an unchanged failing run. No limit under test or queue length is
  raised.

## Acceptance

- Three consecutive saturated passes, or the saturated per-wait table with the
  lines that still fail and a stated hypothesis.
- The longest wait, including overshoot, and each hanging case's chain of wait
  bounds stay below 3600 s.
- At default priority the wall time stays at or under 25 s on a stated load, the
  case names are unchanged, the failing set against
  `git show 8d87a2d6^:scripts/checks.sh` is unchanged, and
  `scripts/checks.sh <worktree> --quick` passes.

## Result

Outcome B: three consecutive saturated passes are **unverified**. The first full
saturated run failed 7 of 21 cases; the second passed, at much lower load, so it
does not show those failures fixed.

For the goal, `scripts/test-checks-build-gate.sh` changed: waits with a 60 s
base are capped at factor 45 (all others stay at 29), case I also reports the
trailing gap when its build is killed at the limit, cases T2 and I run alone,
and the bounds comment is corrected.

Delivery also needed a fix in two other self-tests. The first delivery attempt
failed in `scripts/test-run-unit-tests.sh`, case `cpu-sample-stuck-ps`: macOS
answers EPERM to `killpg` for a process group that holds only zombies, and
`group_gone` did not catch it. The helper now reaps its own children and keeps
polling, so "gone" still means the group no longer exists. The same helper in
`scripts/test-hosted-test-watchdog.sh` has the same fix. A forced zombie group
reproduces the crash with the old helper; it was not recreated under load.

### Saturated runs

8 copies of `yes > /dev/null` on 8 CPUs, self-test started with `taskpolicy -b`
(PRI 4; the `yes` priorities moved between samples). Command:
`taskpolicy -b sh scripts/test-checks-build-gate.sh [T2|I]`; subsets set
`NOIRPX_SELFTEST_WAIT_LOG`, so their wall times are not evidence. Script blobs:
e3a3c729 (T2-2, I-1, I-2; T2-1 not recorded), 53beae1d (full-1), b099c693
(full-2). Loads are 1-minute: before / at self-test start / peak.

| Run | Load | Wall | rc | Factor | Failing |
|---|---|---|---|---|---|
| T2-1 | - / 36.4 / 143 | over 4 h | none | none | no wait recorded |
| T2-2 | 22.3 / 29.3 / 74.5 | 1048 s | 0 | 1 | none |
| I-1 (ran T2 by mistake) | 26.3 / 21.1 / 21.1 | 25 s | 0 | 1 | none |
| I-2 | 20.1 / 23.2 / 24.1 | 60 s | 0 | 1 | none |
| full-1 | 7.5 / 26.7 / 80.1 | 4158 s | 1 | 29 | 7 cases |
| full-2 | 6.0 / 17.8 / 27.9 | 219 s | 0 | 30 | none |

T2-1 ignored the wrapper's SIGTERM and ended with a machine reboot; where it was
stuck is unknown. Its 8 `yes` processes ran until then and were not stopped by
PID. The wrapper was then changed to record the process tree and escalate to
SIGKILL.

Waits from the logged subsets:

| Run | Case and wait | Base | Probe | Actual | Outcome |
|---|---|---|---|---|---|
| T2-2 | T2 exited | 60 s | 544 ms | 27 s | met |
| T2-2 | T2 none_alive | 10 s | 1011 ms | 0 s | met |
| I-1 | T2 exited | 60 s | 229 ms | 18 s | met |
| I-1 | T2 none_alive | 10 s | 467 ms | 0 s | met |
| I-2 | I exited | 120 s | 3533 ms | 45 s | met |

Extended waits in the full runs (no wait log there):

- full-1, factor 29, probe at its 10000 ms bound. Base 60 s: T2 539, T3 573,
  R1 550, R2 545, C1 535, M3 1513 s met; C2 timed out after 1771 s. Base 30 s:
  S1 hang_seen met after 334 s, S1 none_alive timed out after 870 s. Base
  120 s: I met after 1813 s.
- full-2, base 60 s: R1 79 s (factor 29), R2 86 s and C2 72 s (factor 30).

Case I's largest gap between wait marks: 1063 ms (I-2), 10109 ms (full-1,
python-start), 2485 ms (full-2). The retry trigger is 15000 ms, so no retry was
added.

### Constants

- `pace_unit_ms=150`: unchanged and **uncalibrated**; no wait was extended in a
  logged saturated run.
- `pace_cap=29` (bases 10, 30, 120 s): unchanged. S1's 30 s none_alive wait
  timed out at 29; the cap is kept, since a surviving process does not end by
  waiting.
- `pace_cap_60=45`: from full-1 (M3 met after 1513 s, C2 timed out after
  1771 s). full-2 needed at most 86 s, so 45 is **not shown sufficient** under
  load like full-1's.

Longest possible single wait: 3573 s (case I). A hanging case's chain: at most
about 3330 s (T2, T3, R1, R2, C1) or 3080 s (S1-S4). These are computed from
the constants and assume `python3`, `date` and `sleep` start promptly.

### What still fails under heavy load, and why (hypothesis)

- T2, T3, R1, R2, C1: the case's limit under test (15 s or 8 s) applies to
  every step run through `build-limit.py`. On a starved host, in T2, R1 and R2
  it fired on a healthy earlier step (`invalidate mac-debug` in T2, `mac-debug`
  in R1 and R2), so the staged hang was never reached. In T3 and C1 it fired on
  the step under test (`package-release`, `invalidate mac-debug`) before the
  hang stand-in had recorded its processes, so the kill of the staged tree was
  not checked. No limit under test was raised.
- C2: the harness's own cap was too low (changed to 45, not retried at that
  load).
- S1: one fake sleeper in its own process group survived (`processes still
  alive`). Likely cause, not proven: `kill_trees` in
  `scripts/hosted-test-watchdog.py` falls back to the root process groups when
  its `ps` read times out, which leaves exactly such a process. A higher cap
  cannot help; the fallback predates this goal.
- M3 passed in full-1, but its flood did not finish within 30 s, so the drain
  was not tested in that run.

### Checks at 08e2f1ace

- At 341569e5c (later changes are the 60 s cap, comments and message text):
  subsets T2 and I pass and print no PASS line; wrong arguments exit 2.
- Default priority: passes in 24 s at load 6.25 (PRI 31); 21 case names, no
  changed spawn line or assertion.
- Failing set against `8d87a2d6^:scripts/checks.sh`: identical, 36 lines.
- A 20 s stall injected into case I fails it and reports the gap.
- Scratch copies with changed constants: T2 with the timeout change fails as
  intended (`checks.sh not stopped within 1s`). With a 75 s limit, pacing unit
  1 ms and the probe stubbed at 100 ms, T2 waits up to 2700 s at factor 45 and
  fails only on `the limit is not named` (expected for that limit); case I waits
  up to 3480 s at factor 29 and passes. A first try without the stub read a
  30 ms probe and never reached the cap of 45.
- `scripts/checks.sh <worktree> --quick` passes (4391 passed, 50 skipped, no
  warnings). One earlier run at load 30-54 failed only in
  `scripts/test-hosted-test-watchdog.sh`, case `unwatched`, a case this goal
  does not touch.
- No `yes` process was left by any run that wrote its summary.
- Code review: approved.

No showcase scenario: test tooling only. App builds and iPhone: not run here.

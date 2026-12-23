---
id: checks-build-gate-selftest-saturated-runs
title: Calibrate the build gate self-test under saturation and pass it three times
status: planning
priority: 6
complexity: 6
track: infra
depends: [checks-build-gate-selftest-saturated-calibration]
blocked-by: ["a delivering runner that may run taskpolicy -b and yes; granting it is the project owner's decision"]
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

---
id: checks-build-gate-selftest-saturated-pass
title: The build gate self-test passes three saturated background-priority runs
status: planning
priority: 6
track: infra
depends: [kill-trees-slow-process-table]
blocked-by: []
areas: [tests-infra]
---

## Why

`checks-build-gate-selftest-bg-saturated` made the self-test's own waits extend
with the measured slowdown, but its one saturated run (`taskpolicy -b`, 8 `yes`
on 8 CPUs, peak load 141, factor 29, 4223 s) still failed. T2, R1 and S1 fail
on a slow process table (`kill-trees-slow-process-table`). Case I fails because
mac-debug hits the 15 s limit under test, so the later queued builds leave no
wait mark. The slowdown constants (`pace_unit_ms` 150, `pace_cap` 29) were never
calibrated: the saturated measurement was aborted, and it logged a T2 await of
2119 s, above 60 x 29.

## Scope

Diagnose why case I's mac-debug run exceeds 15 s of non-queued time under
saturation, and fix the cause without raising any limit under test or a queue
length. Calibrate unit and cap from one completed saturated measurement. Keep
the harness's longest wait below the fake sleeper's 3600 s. A saturated run
costs about 70 minutes, so find a cheaper reproduction of each failure first
(for example a PATH shim that delays one command).

## Acceptance

1. `taskpolicy -b sh scripts/test-checks-build-gate.sh` passes three times in a
   row while 8 copies of `yes > /dev/null` run on 8 CPUs. The command, 1-minute
   load before each run, priority and wall times are in `## Result`.
2. Case I's saturated failure is explained with measured evidence, and the
   change addresses that cause.
3. At default priority the wall time stays at or under 25 s. The 21 case names
   and the failing set against `git show 8d87a2d6^:scripts/checks.sh` are
   unchanged.

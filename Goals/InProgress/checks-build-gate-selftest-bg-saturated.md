---
id: checks-build-gate-selftest-bg-saturated
title: Make the build gate self-test pass at background priority under CPU saturation
status: inprogress
priority: 5
complexity: 5
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

Delivery sessions run at background priority (PRI 4). Under `taskpolicy -b`
with 8 copies of `yes > /dev/null` on 8 CPUs, `scripts/test-checks-build-gate.sh`
fails only on wall-clock bounds (60/120 s timeouts and "the fake never hung"),
both before and after `checks-build-gate-selftest-speed`: the parallel version
in 13 cases (2238 s, peak load 49), the serial version in 5 (1269 s, peak load
91). The two peak loads differ, so the counts are not a comparison. A busy
delivery host can therefore fail a merge gate falsely.

## Scope

- `scripts/test-checks-build-gate.sh` only. Find which waits in the failing
  cases measure host scheduling rather than the behavior under test (the run's
  own timeouts and the waits for the fake build to hang), and turn them into
  event waits or bounds that grow with the measured slowdown.
- A case's limit stays below its queue length; no limit is raised just to
  absorb load.
- The parallel group may be made smaller at background priority if that is
  measured to help.

## Acceptance

- `taskpolicy -b sh scripts/test-checks-build-gate.sh` passes three times in a
  row while 8 copies of `yes > /dev/null` run on 8 CPUs. Command, 1-minute load
  before each run, priority and wall times are in `## Result`.
- At default priority without added load the wall time stays at or under 25 s.
- The 21 case names, and the set of cases failing against
  `git show 8d87a2d6^:scripts/checks.sh`, are unchanged.
- A mutant that removes each relaxed wait's underlying condition still fails
  only that case.

## Result

Written at delivery.

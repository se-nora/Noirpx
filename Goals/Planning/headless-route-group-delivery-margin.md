---
id: headless-route-group-delivery-margin
runner: claude
title: Route group times are read from real delivery gates
status: planning
priority: 30
complexity: 2
track: tooling
depends: [headless-route-test-case-allowance]
blocked-by: []
areas: [tests-infra, app-host]
---

## Why

The hosted route cases run in ten groups so that each fits the 1800 s per-case
allowance. Their times are known only at default priority (slowest group 26.8 s)
under a load that barely competed with the test host, so the margin on a busy
delivery machine is unmeasured. At the 20x to 100x slowdown seen for hosted
tests under delivery load, a group could miss the 450 s margin or the allowance.

## Scope

- Read the `testRouteGroup0` to `testRouteGroup9` times from the hosted logs of
  at least three delivery gate runs that include the ten groups. No
  `taskpolicy` is needed.
- Record the test host's priority and the machine load where the logs or a
  sampler give them.
- Split the groups further only if the slowest group exceeds 450 s.
- Non-goals: the 1800 s allowance, the watchdog, the route scripts.
- Ready to move to Todo once three such gate logs exist.

## Acceptance

- `## Result` lists each run's log path, slowest group time T and 1800 / T, and
  says whether the test host was backgrounded.
- T <= 450 s in every backgrounded run, or the groups are split and measured
  again.
- If no run was backgrounded, the margin stays marked unverified.

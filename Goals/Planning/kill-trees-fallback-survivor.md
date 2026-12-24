---
id: kill-trees-fallback-survivor
title: Do not leave a hung build's process alive when the process table read fails
status: planning
priority: 30
track: infra
depends: []
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
complexity: 6
---

## Why

In a saturated run of `scripts/test-checks-build-gate.sh` (peak load 80), case
S1 left one fake sleeper alive in its own process group. The likely cause, not
proven, is the stated fallback of `kill_trees` in
`scripts/hosted-test-watchdog.py`: when its `ps` read fails or passes the 15 s
deadline it kills only stopped pids and the roots' process groups.

In the same run, case C1's output says "a process outside the build still holds
its output" for `invalidate mac-debug`. This may be a second survivor; that is
not proven.

## Scope

- Log when the fallback runs, so a survivor can be attributed.
- Find descendants in their own process group when the first read fails, for
  example by a retry within a stated bound.
- `scripts/build-limit.py` must not report "its process tree was killed" after
  the fallback ran.
- `kill_trees` stays bounded and never raises.

## Acceptance

- A case in `scripts/test-hosted-test-watchdog.sh` with a `ps` that fails once
  or stalls past the deadline shows no survivor, or an output line saying which
  processes may survive.
- The existing `kill-trees-*` cases and the build gate self-test pass.

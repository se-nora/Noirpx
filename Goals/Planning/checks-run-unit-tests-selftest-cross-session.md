---
id: checks-run-unit-tests-selftest-cross-session
title: Concurrent run-unit-tests self-tests see and kill each other's processes
status: planning
priority: 3
complexity: 2
track: infra
depends: []
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

`scripts/test-run-unit-tests.sh` looks for survivors with `pgrep -f
"sleep 3217"` and then runs `pkill -9 -f` on the same pattern. The pattern
matches every worktree on the machine, so two concurrent check runs fail each
other with "FAIL hang-setup: processes survived", and one kills the other's
fixture. Seen during delivery of audio-mlx-sfx-new-events.

## Scope

- Make the fixture's child process identifiable per run, and match only that.

## Acceptance

- Two copies of the self-test run at the same time both exit 0.

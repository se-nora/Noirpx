---
id: checks-run-unit-tests-selftest-cross-session
title: Concurrent run-unit-tests self-tests see and kill each other's processes
status: inprogress
priority: 3
complexity: 2
track: infra
depends: []
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

`scripts/test-run-unit-tests.sh` looks for survivors with `pgrep -fl
"$work|sleep 3217"` (line 100), waits for the hang with `pgrep -f "sleep 3217"`
(line 151) and then runs `pkill -9 -f` on the same pattern (line 101). The
literal `sleep 3217` matches every worktree on the machine, so two concurrent
check runs fail each other with "FAIL hang-setup: processes survived", and one
kills the other's fixture. Concurrent delivery gates are normal in the loop
(machine-wide heavy slots allow several checks at once), so the self-test must
only see its own processes.

## Scope

- `scripts/test-run-unit-tests.sh`: make the fixture's hanging child
  identifiable per run (a sleep duration or argument that embeds the run's
  unique `$work` name, or a per-run marker in the command line) and use that
  identifier for the survivor check, the "hang started" wait and the `pkill`.
  The fixture package source that starts the child lives in the heredocs of
  the same script.
- Non-goals: `scripts/run-unit-tests.py`; other self-tests.

## Acceptance

- Two copies of `sh scripts/test-run-unit-tests.sh` started at the same time
  both exit 0 (output recorded in `## Result`).
- `grep -n "sleep 3217" scripts/test-run-unit-tests.sh` is empty, or the only
  hits are the fixture's own per-run-unique form.
- A surviving fixture process of the run still fails `no_survivors` (the check
  keeps its meaning).

## Result

Written at delivery.

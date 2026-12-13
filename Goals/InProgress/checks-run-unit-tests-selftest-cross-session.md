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

`scripts/test-run-unit-tests.sh` (the only code file) now starts the hanging
fixture child with `$work/hang-child` as its argv[0] and matches only `$work`
and that path in the survivor check, the "hang started" wait and the `pkill`.
The script resolves `$work` to its physical form and fails closed if it holds a
pgrep regex character.

Two copies started together (2026-12-13), 23 `ok` lines each:

```
copy A  start 17:15:09  end 17:17:43  all run-unit-tests self-tests passed  exit=0
copy B  start 17:15:11  end 17:17:45  all run-unit-tests self-tests passed  exit=0
```

- `grep -n "sleep 3217" scripts/test-run-unit-tests.sh`: no hits.
- Survivor check keeps its meaning: with a runner copy that kills only root
  PIDs, the run exits 1 with `FAIL hang: processes survived`, listing its own
  `.../run-unit-tests-selftest.n8aYGM/hang-child 3217`.
- An unrelated `sleep 3217` alive during a run: exit 0, and it stayed alive.
- Red on main: main's script (duration changed to 4217, `pkill` disabled)
  fails with `FAIL hang: processes survived` on an unrelated `sleep 4217`. This
  shows the cross-match, not two main runs failing each other.
- `scripts/checks.sh --quick` exited 1:
  `HeadlessWatchdogTests.testFiveThousandTicksIdleCaveCompletes` measured
  4011.9 ms CPU against a 4000 ms bound at load about 15; the suite passed when
  run alone (tracked by `watchdog-cpu-bound-change`). The steps after the unit
  tests did not run. `--quick` does not include this self-test.

Unverified before delivery: `checks.sh --full` (the delivery gate), copies run
from two different worktrees, concurrent delivery gates. Worktrees that still
carry the old script can keep failing each other until they update from `main`.
No showcase scenario or visual check: tooling only.

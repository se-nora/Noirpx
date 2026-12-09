---
id: test-runner-slot-wait
title: Test runner limits ignore time queued for build slots
status: inprogress
priority: 20
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [tooling]
---

## Why

The loop now caps heavy builds machine-wide (`~/.config/opencode` skill
`noirpx-loop-v2`, `scripts/with-slot.sh`; `swift` and `xcodebuild` on PATH are
shims that queue for one of two slots). `scripts/run-unit-tests.py` limits each
`swift` call to `BUILD_LIMIT` and `TEST_WALL_LIMIT` (3600 s) of wall time, so a
call that spends the hour queued behind other builds ends with a false
`TIMEOUT` and the advice to "find the loop". Two repository instructions also
disagree about the warning gate, and the header of `scripts/checks.sh` says
the builds reuse the worktree's `.build`, which the warning gate's clean
builds do not.

## Scope

- `run_limited` in `scripts/run-unit-tests.py` passes the child an environment
  variable `NOIRPX_SLOT_WAIT_MARK` naming a temp file. The slot shim touches it
  on every poll while it waits for a slot (already implemented in
  `with-slot.sh`). `run_limited` treats a modification of that file like a
  matching progress line: the wall and CPU windows restart. A run that never
  waits behaves exactly as before; a hung call that is not queued still times
  out.
- `scripts/test-run-unit-tests.sh` gets a case with a fake slot-waiting child
  (a script that touches `$NOIRPX_SLOT_WAIT_MARK` for longer than the wall
  limit, then exits 0) that must pass, and the existing blocked-test case must
  still exit 124.
- `AGENTS.md`, "Build warnings": say that in a loop pass `merge-goal.sh` runs
  the warning gate at delivery (it sets `NOIRPX_WARNING_GATE=1`), so a pass
  limited to `--quick` need not run it by hand; interactive sessions still run
  it before reporting Swift changes done.
- `scripts/checks.sh` header: the warning gate's three builds are clean and
  live in `.build/warning-gate/`; only the unit-test and hosted-test builds
  reuse the worktree's build directories.

## Acceptance

- `sh scripts/test-run-unit-tests.sh` passes, including the new slot-wait case
  and the unchanged hung and blocked cases.
- With `NOIRPX_SLOT_WAIT_MARK` unset, `run-unit-tests.py` behaves as before.
- The two documentation changes are present; no warning is added.
- Tooling-only change: no showcase scenario.

---
id: hosted-host-kill-post-mortem
title: A hosted host killed from outside leaves a post-mortem
status: inprogress
priority: 6
complexity: 3
track: tooling
depends: [hosted-host-memory-profile]
blocked-by: []
areas: [tests-infra]
group: checks-hosted-host-low-swap-kill
---

## Why

A hosted test host killed from outside (jetsam, xcodebuild) still prints
nothing that points to the cause. The 2026-12-13 kills were explained only where
a `JetsamEvent` report happened to be found by hand.

## Scope

- In `scripts/hosted-test-watchdog.py`, with `--memory-report`: when the command
  exits non-zero, the host is gone and the watchdog did not stop it, print the
  host's last footprint, the last test started and the path of any
  `JetsamEvent-*.ips` modified since the run started.
- A failure of any probe is skipped and never changes the exit code.
- `--jetsam-dir` (default `/Library/Logs/DiagnosticReports`) so the self-test
  can use a temporary directory.
- README hosted-watchdog section.

## Acceptance

1. A fake host killed with `kill -9` prints the post-mortem, including a fixture
   report found through `--jetsam-dir`.
2. A passing run and a stop made by the watchdog print none.
3. `sh scripts/test-hosted-test-watchdog.sh` passes with the existing cases
   unmodified, and `scripts/checks.sh <worktree> --quick` passes.

## Result

With `--memory-report`, `scripts/hosted-test-watchdog.py` now prints a
`hosted post-mortem:` block on stderr when the command ends on its own non-zero,
a started test has no finish line and no known host process is alive: the
unfinished tests with their footprint, the last test started and the
`JetsamEvent-*.ips` reports written since the run started (`--jetsam-dir`). Exit
codes are unchanged. README and docstring state the limits.

Differences from the scope:

- The footprint is each unfinished test's peak, not the last reading: after
  xcodebuild relaunches a host, the last reading belongs to the replacement.
- A run with no unfinished test prints nothing, so ordinary test failures stay
  quiet. A host killed between tests or before the first one also prints
  nothing.

Self-test green (existing cases unmodified; the new case fails without the
call), `checks.sh --quick` green. QA skipped: tooling only; review and tests
cover every criterion. No showcase scenario: tooling only.

Unverified:

- No real hosted `xcodebuild` run or jetsam kill: only a fake host.
- Whether xcodebuild prints a `failed` line for a killed test, which would hide
  the block. Follow-up: `hosted-host-kill-real-run-check`.
- Whether the real `/Library/Logs/DiagnosticReports` is readable and a report is
  written before the run ends.
- A finish line glued to unterminated app output would be missed, so an ordinary
  failure could then print a block.

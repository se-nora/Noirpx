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

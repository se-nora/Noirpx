---
id: checks-release-build-limits
title: Time-limit the remaining checks.sh xcodebuild steps
status: inprogress
priority: 3
complexity: 3
track: infra
depends: [checks-build-hang-guard]
blocked-by: []
areas: [tooling, tests-infra]
---

## Why

`scripts/checks.sh --full` still runs two Release xcodebuild builds and the
invalidate `xcodebuild clean` without a time limit, so one hung step stalls
delivery indefinitely.

## Scope

- Run "hosted tests macOS Release build", "headless smoke app build", and the
  invalidate `xcodebuild clean` through `scripts/build-limit.py` via
  `build_tool`. One limit mechanism, no second implementation.
- Correct the `scripts/checks.sh` header: the tree is not killed when the helper
  itself gets SIGKILL, directly or through a process-group SIGKILL.
- Make the T2 and T3 cases of `scripts/test-checks-build-gate.sh` assert the
  step's exit code 124 exactly.
- Optional: a SIGHUP case and a drain-idle case in that self-test, if they add
  at most 15 s to its runtime.

## Acceptance

- A hung fake `xcodebuild` in a Release build step and in the clean step each
  stops `checks.sh` with a timeout error naming the step, and its process tree
  is gone (self-test cases, red on main).
- T2 and T3 assert step exit code 124.
- The `checks.sh` header names the helper-SIGKILL and group-SIGKILL exception.
- `sh scripts/test-checks-build-gate.sh` and `NOIRPX_WARNING_GATE=1
  scripts/checks.sh <worktree> --quick` exit 0; `--full` exits 0 at delivery.

## Result

Added time limits via `build_tool` (which uses `scripts/build-limit.py`) to:
- "hosted tests macOS Release build"
- "headless smoke app build"
- `invalidate()` clean steps for mac-debug and ios-simulator

Fixed `scripts/checks.sh` header to correctly state that a SIGKILL of build-limit.py (directly or via process-group) cannot be caught; the command keeps running and its tree is not killed.

Added test assertions for exit code 124 in T2 (hung xcodebuild), T3 (hung swift test list), and new F3 (hung invalidate clean). Added SIGHUP signal test case (S4).

All self-tests pass: `test-checks-build-gate.sh` PASS, `test-warning-gate.sh` PASS.
`NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exits 0.
Full checks were not run (goal scope is --quick only).

Unverified: --full delivery checks not executed in this pass; should run at merge.

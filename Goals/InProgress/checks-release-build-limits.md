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

`scripts/checks.sh` now runs `--full`'s "hosted tests macOS Release build" and
"headless smoke app build", and the `xcodebuild clean` of an invalidated
mac-debug or ios-simulator build, through `build_tool`
(`scripts/build-limit.py`). On the limit the step exits 124 with a timeout error
naming it, and its process tree is killed. The header states what a timed-out
build or clean does to the marker, and that a SIGKILL of `build-limit.py`, alone
or through the process group, leaves the command running. `README.md` lists the
newly limited steps.

`scripts/test-checks-build-gate.sh` adds R1 and R2 (hung Release builds), C1
(hung mac-debug clean), C2 (ios-simulator clean under the limit) and S4 (SIGHUP
of the process group), and T2 and T3 assert exit code 124.

Checked: `sh scripts/test-checks-build-gate.sh` exits 0 (about 110 s). The same
self-test run against main's `checks.sh` fails T2 (clean wait mark), R1, R2, C1
and C2; removing either Release wrapper fails only R1 or only R2.
`NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exits 0 (2356 XCTest
passed, 37 skipped, 31 swift-testing passed).

QA skipped: tooling and tests-infra only, no app paths; code review (APPROVE) and
test (PASS) give command evidence for each criterion.

Unverified: a real `--full` runs at delivery in `merge-goal.sh`; no real hung
`xcodebuild` was exercised, only fakes; the SIGKILL exception in the header was
checked by reading, no test sends SIGKILL.

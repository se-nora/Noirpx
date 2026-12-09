---
id: checks-build-hang-guard
title: Time-limit the standalone build steps in checks
status: inprogress
priority: 3
complexity: 3
track: infra
depends: [warnings-as-errors-gate]
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

`scripts/checks.sh` runs the package build (`swift test list`) and the two
xcodebuild builds as standalone `build_and_gate` steps without a time limit
(`scripts/run-unit-tests.py` has one, `BUILD_LIMIT`, for its own calls only),
so one hung build stalls checks and delivery indefinitely. A gate exit caused
by a grown or malformed `Tests/WarningBaseline.txt` also marks a healthy build
for a cold rebuild, though the build itself reported no new warning.

## Scope

- Put the `build_and_gate` build steps under a time limit comparable to
  `run-unit-tests.py`'s, stopping the whole build process tree on expiry.
- Mark a build for a cold rebuild only when the gate reports an unbaselined
  warning, not when it fails on the baseline itself.

## Acceptance

- A build step that exceeds the limit fails `checks.sh` with a named timeout
  error and writes no `<name>.gate-failed` marker (self-test with a sleeping
  fake command).
- A grown baseline makes the gate fail and creates no marker (self-test).
- `sh scripts/test-warning-gate.sh` and `scripts/checks.sh <worktree> --full`
  exit 0.

## Result

Every `build_and_gate` build in `scripts/checks.sh` runs through
`scripts/build-limit.py` with a wall-clock limit (`NOIRPX_CHECKS_BUILD_LIMIT`,
default 3600 s; time waiting for a build slot does not count). Expiry or an
interrupted run kills the build's process tree. A gate failure caused only by a
grown or malformed warning baseline exits 3 and writes no `.gate-failed` marker.
`scripts/test-checks-build-gate.sh` drives the real `checks.sh` with fake build
tools in every mode and adds about 80 s to each.

No Swift, Xcode, or Metal file changed, so there is no showcase scenario or
visual check.

Unverified:

- A real hung `xcodebuild` or `swift` (fakes only). The slot-wait exclusion was
  tested with a fake touching the wait mark, not the real `with-slot.sh` queue.
- Before delivery, only `--quick` ran the new self-test; the `--full` and `--ios`
  wiring was read in the diff. `merge-goal.sh` runs `--full`.
- No dedicated case for SIGHUP, SIGINT to `checks.sh` alone, `checks.sh` dying
  alone, usage or bad-limit exit 2, command-not-found exit 127, or output-loss
  exit 1. The timeout cases assert a nonzero exit, not exactly 124.

Known limits:

- SIGKILL of the helper, or of the whole `checks.sh` process group, leaves the
  build running (it has its own session). The `checks.sh` header does not name
  this exception.
- A daemonized process that escapes the tree is not killed. An output-loss
  failure leaves no `.gate-failed` marker.
- The two Release builds and the `xcodebuild clean` in `--full` still have no
  limit: follow-up `checks-release-build-limits`. Self-test speed:
  `checks-build-gate-selftest-speed`.

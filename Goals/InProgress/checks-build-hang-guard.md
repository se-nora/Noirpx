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

Written at delivery.

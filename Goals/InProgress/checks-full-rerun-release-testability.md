---
id: checks-full-rerun-release-testability
title: A second checks.sh --full run in one worktree builds its hosted tests
status: inprogress
priority: 3
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

`scripts/checks.sh --full` builds the hosted tests into `DerivedData/mac-release`
with `ENABLE_TESTABILITY=YES` (checks.sh lines 281-293), then "headless smoke
app build" builds the plain Release app into the same directory (lines 305-308).
The next `--full` run in that worktree fails "hosted tests macOS Release build"
with `SimulationCore.swiftmodule ... module built without '-enable-testing'`.
`merge-goal.sh` runs the checks again whenever `main` moves during them, so a
delivery fails with no fault in the branch (seen on audio-mlx-sfx-new-events:
first run passed, second failed). A delivery gate that fails on its own rerun
costs a whole checks run; stable gates are part of the verification pillar.

## Scope

- Give the two Release builds separate derived data so neither can poison the
  other: the plain shipping Release build for the headless smoke goes to its
  own directory (for example `DerivedData/mac-release-app`), the testable
  build stays in `DerivedData/mac-release`. The smoke keeps testing the
  shipping configuration (no `ENABLE_TESTABILITY`).
- Update every consumer of the app path in the same change:
  `scripts/checks.sh` (the "bundle audio origin" step at line 309 and the smoke
  step), `scripts/headless-smoke.sh` (default `app` path, line 16), the fake
  `xcodebuild` case table in `scripts/test-checks-build-gate.sh` (line 81 keys
  on `DerivedData/mac-release`) so the self-test keeps covering both builds'
  limits, and the README headless section (README.md lines 193, 301, 467-472,
  which also documents the "Library not loaded" workaround this removes).
- `scripts/hosted-test-watchdog.py` keeps pointing at the testable build.
- Non-goals: build time budgets, the `--quick` and `--ios` modes, the loop
  skill's `references/project-contract.md` (it builds its own Release app for
  operators; mention in the report if its path should follow).

## Acceptance

- Two `scripts/checks.sh <worktree> --full` runs in a row in one worktree both
  exit 0 (run recorded in `## Result`).
- `sh scripts/test-checks-build-gate.sh` passes and still exercises the limits
  of both Release builds.
- `grep -rn "mac-release" scripts README.md docs` lists only paths that match
  the build they name (testable vs plain app).

## Result

Written at delivery.

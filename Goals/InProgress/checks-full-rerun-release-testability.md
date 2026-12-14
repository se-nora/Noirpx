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

`scripts/checks.sh --full` now gives its two Release builds separate derived
data. The testable build (`ENABLE_TESTABILITY=YES`, `build-for-testing`) and
the hosted AppleHostTests run use `DerivedData/mac-release-testable`, and the
watchdog finds the test host there. The plain shipping Release app for the
bundle audio origin check and the headless smoke test stays in
`DerivedData/mac-release`. The layout is mirrored on purpose: the folder
everything else uses for the plain app (README headless section,
`scripts/headless-smoke.sh`, `scripts/noirpx-headless`, docs/game-states.md)
keeps its path, so only the build used by `--full` alone moved. A plain build
no longer leaves non-testable modules where the next testable build fails, and
the headless app no longer needs a rebuild after a test run (the
"Library not loaded" workaround is gone from docs/game-states.md). The build
gate self-test's fake `xcodebuild` now finds Release builds by configuration
and records each build's folder and testability. Case R2 checks the layout and
fails against main's checks.sh.

Runs of `scripts/checks.sh <worktree> --full` on a8310e5d in one worktree:
- run 1: exit 1 in the run-unit-tests self-test, case `blocked` (its 20 s wall
  limit stopped the Swift Testing pass at 0 s CPU). That script is unchanged
  on this branch, and the run never reached either Release build. The
  self-test alone then passed.
- run 2: exit 0 (2903 unit, 539 hosted, 3 skipped; 1723 s).
- run 3: exit 0 (same counts; 1646 s). This is the second run over run 2's
  plain build, which is when the old layout failed.

`sh scripts/test-checks-build-gate.sh`: exit 0. `grep -rn "mac-release" scripts
README.md docs`: every path matches its build. Code review, test and QA passed.

Unverified: the original second-run compiler failure was not reproduced on
main; no merge-goal.sh rerun after main moves had happened at acceptance. The
README and checks.sh comment say neither kind of build can reuse the other's
modules, but only testable-after-plain is shown to fail that way. The flaky
`blocked` case is tracked in `run-unit-tests-selftest-blocked-flake`. The loop
skill's `references/project-contract.md` builds its own Release app; its path
still matches the plain app in `DerivedData/mac-release`.

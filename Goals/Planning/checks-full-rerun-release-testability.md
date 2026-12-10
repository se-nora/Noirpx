---
id: checks-full-rerun-release-testability
title: A second checks.sh --full run in one worktree builds its hosted tests
status: planning
priority: 3
complexity: 3
track: infra
depends: [checks-release-build-limits]
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

`scripts/checks.sh --full` runs the hosted tests from `DerivedData/mac-release`
with `ENABLE_TESTABILITY=YES`, then "headless smoke app build" builds Release
into the same directory without it. The next `--full` run in that worktree
fails "hosted tests macOS Release build" with `SimulationCore.swiftmodule ...
module built without '-enable-testing'`. `merge-goal.sh` runs the checks again
whenever `main` moves during them, so a delivery fails with no fault in the
branch. Seen on audio-mlx-sfx-new-events: the first run passed, the second
failed.

## Scope

- Make the two Release builds unable to poison each other (separate derived
  data, or the same settings), without losing coverage of the shipping Release
  build in the headless smoke.

## Acceptance

- Two `scripts/checks.sh <worktree> --full` runs in a row in one worktree both
  exit 0.

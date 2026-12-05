---
id: checks-seeded-builds-batched-tests
title: Seed goal worktree build caches and batch unit test processes
status: inprogress
priority: 5
complexity: 5
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
group: ""
runner: claude
---

## Why

`scripts/checks.sh --full` takes about 15 minutes in a fresh goal worktree.
Profiled on 2026-12-05 (M3, 8 cores, under load from parallel goal checks):
the cold Release SwiftPM build takes 536 s and the cold macOS Debug
`xcodebuild` 225 s, because every new worktree starts without `.build` and
`DerivedData`. The tests themselves take about 240 s wall and 430 s CPU, of
which about 150 s CPU is process start-up: `swift test --parallel` launches a
separate `xctest` process for each of the 1542 tests (about 0.1 s CPU each).
Its xUnit times are reported per output batch, not per test, so
`scripts/test-timings.sh` cannot show which tests are slow.

## Scope

- `scripts/new-goal-worktree.sh` seeds the new worktree's `.build` and
  `DerivedData/{mac,ios-simulator}` with copy-on-write clones of the newest
  usable cache, so the first checks build incrementally.
- The unit test step of `scripts/checks.sh` runs the XCTest bundles through a
  runner that starts a bounded number of `xctest` processes, each running a
  batch of tests, scheduled longest first from recorded per-test durations.
  Every listed test must report a result; a crash, a missing result, or a
  failure fails the step.
- `scripts/test-timings.sh` prints real per-test durations from that runner.
- README and PLAN describe the current behaviour.

## Acceptance

- A fresh worktree created by `new-goal-worktree.sh` reaches its first test
  in a small fraction of the cold build time, and the measured times are
  recorded.
- The runner runs the same test set as `swift test` (same count, same
  skips), fails on a failing test, on a crashing test, and on a test that
  never reports, and uses fewer process launches; the CPU and wall time are
  measured against `swift test --parallel`.
- `scripts/checks.sh <wt> --quick|--full|--ios` pass on the branch.

## Result

---
id: checks-seeded-builds-batched-tests
title: Measure build cache seeding and batch unit test processes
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

- Measure whether seeding a new worktree's `.build` and `DerivedData` with
  copy-on-write clones of another worktree's caches makes its first build
  incremental, and land the seeding only if it does.
- The unit test step of `scripts/checks.sh` runs the XCTest bundles through a
  runner that starts a bounded number of `xctest` processes, each running a
  batch of tests, scheduled longest first from recorded per-test durations.
  Every listed test must report a result; a crash, a missing result, or a
  failure fails the step.
- `scripts/test-timings.sh` prints real per-test durations from that runner.
- README and PLAN describe the current behaviour.

## Acceptance

- The cache-seeding measurements are recorded, with the seeding landed only
  if a seeded build is a small fraction of a cold one.
- The runner runs the same test set as `swift test` (same count, same
  skips), fails on a failing test, on a crashing test, and on a test that
  never reports, and uses fewer process launches; the CPU and wall time are
  measured against `swift test --parallel`.
- `scripts/checks.sh <wt> --quick|--full|--ios` pass on the branch.

## Result

Cache seeding is not landed: no variant made a new worktree's build
incremental. Measured at the same commit, with identical file dates from the
`restore-file-dates` checkout hook (M3, machine under load from other goals):

| Build | From scratch | Seeded |
| --- | --- | --- |
| SwiftPM Release, `.build` cloned from another worktree | 244 s wall, 256 s CPU | 299 s wall, 240 s CPU |
| SwiftPM Release, built through one stable symlink path | 171 s wall, 242 s CPU | 154 s wall, 217 s CPU |
| xcodebuild macOS Debug, `DerivedData` cloned | 84 s wall, 170 s CPU | 85 s wall, 173 s CPU |

SwiftPM and Xcode key their build state on the real absolute path of the
worktree (SwiftPM resolves a symlinked package path to the real one), so a
cache is rebuilt as soon as the worktree path differs. Xcode's compilation
cache sits inside each `DerivedData` without path remapping, and passing the
compiler's caching flags (`-cache-compile-job`, `-cas-path`,
`-scanner-prefix-map`) through `swift test -Xswiftc` fails the build, because
the remapped build directory hides the SDK stat cache. Reusing a build cache
across goals would need worktrees at stable, reused paths.

Batched unit tests: `scripts/checks.sh` runs the unit tests through
`scripts/run-unit-tests.py`. On the same warm build of main:

| Run | Processes | Wall | CPU |
| --- | --- | --- | --- |
| `swift test --parallel -c release --skip-build` | ~1600 | 152 s | 463 s |
| runner, first run (no recorded durations) | 263 | 123 s | 320 s |
| runner, with recorded durations | 127 | 123 s | 289 s |

Both report the same results: 1541 XCTest passed, 32 skipped, 31 Swift Testing
passed. The runner's own CPU includes the no-op build and listing.
`scripts/test-run-unit-tests.sh` checks that the runner passes a clean suite
and fails on a failing test, a crashing test (rerunning the unstarted tests of
its batch), and a failing Swift Testing test.

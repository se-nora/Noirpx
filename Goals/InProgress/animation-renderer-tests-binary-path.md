---
id: animation-renderer-tests-binary-path
title: Run TestAnimationRendererTests against the binary built with them
status: inprogress
priority: 20
complexity: 2
track: infra
depends: []
blocked-by: []
areas: [test]
group: ""
runner: claude
---

## Why

`TestAnimationRendererTests.findExecutable()` looks for the
`TestAnimationRenderer` tool at `<working directory>/.build/debug/TestAnimationRenderer`
and throws `XCTSkip` when it is not there. The checks build in Release, and
SwiftPM's build system puts products under `.build/out/Products/<Config>/`.
So in every fresh goal worktree all 7 tests of the class skip silently under
`scripts/checks.sh`: the unit test step reports 39 skipped instead of 32.
Where an old `.build/debug` symlink exists (the integration worktree), the
tests run against a stale Debug binary rather than the one built with them.
Found on 2026-12-05 while profiling the test suite.

## Scope

- `findExecutable()` finds the `TestAnimationRenderer` executable built for
  the same configuration as the test bundle, for example next to the test
  bundle in its Products directory (`Bundle(for:)`), not a path relative to
  the working directory.
- A missing executable fails the test instead of skipping it: the package
  always builds the tool, so its absence is a build problem. The `ffmpeg`
  skip in `testGIFOutputIfFFmpegAvailable` stays.

## Acceptance

- In a fresh worktree, `python3 scripts/run-unit-tests.py` reports the 7
  `TestAnimationRendererTests` as run, not skipped (default tier: 32 skipped,
  not 39), and they pass.
- The tests also pass under `-c debug` (`scripts/checks.sh <wt> --ios`).
- `scripts/checks.sh <wt> --quick` passes.

## Result

`findExecutable()` resolves `TestAnimationRenderer` next to the test bundle
(`Bundle(for:)`, the configuration's Products directory) and throws a failing
`MissingRendererExecutable` naming the path instead of `XCTSkip`; the ffmpeg
skip stays. Only `TestAnimationRendererTests.swift` changed. Evidence: on a
fresh main worktree all 7 tests skipped (1627 passed, 39 skipped); on the
branch `scripts/checks.sh --quick` exits 0 with 1634 passed, 32 skipped; the
focused Release and Debug runs pass 7 of 7 (about 3 s total); with the binary
moved aside the test fails with the path; `swift test list -c release`
rebuilds the tool without a test-target dependency. QA skipped: test-only
change in area `test`, no visual paths, review APPROVE and tester PASS cover
every criterion. Follow-up: `Goals/Planning/animation-renderer-runtool-pipe-drain.md`.

Unverified: the full `scripts/checks.sh --ios` Debug suite (a focused
`swift test --filter TestAnimationRendererTests -c debug` ran instead); XCTest
prints the error's struct form rather than its `errorDescription` (the path is
in the message either way); timings are local.

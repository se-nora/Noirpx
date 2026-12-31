---
id: ios-check-debug-tests
title: Make checks.sh --ios able to pass again
status: inprogress
priority: 5
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
complexity: 4
---

## Why

`scripts/checks.sh <worktree> --ios` cannot pass. Its last long step runs the unit tests in Debug
(`scripts/run-unit-tests.py -c debug`), and three tests fail there on unchanged `main`:

- `HeadlessWatchdogTests.testFiveThousandTicksIdleCaveCompletes`: 4355 to 5480 ms of CPU time, limit 4000 ms.
- `PlayerStatusAllocationTests.testAdvancePlayerStatusesDoesNotAllocate`: 600 allocations, expected 0.
- `PlayerStatusConsequenceTests.testWaterContactStepDoesNotAllocate`: 600 allocations, expected 0.

Every other mode runs the unit tests in Release, where the three pass, so only `--ios` shows this. A check that is always
red hides a real failure of the iOS build beside it.

## Scope

- For each of the three tests, find out whether only the missing optimizer makes it fail, or a defect that Release
  hides. A defect gets fixed.
- Decide from the header and the git history of `scripts/checks.sh` whether `--ios` should run the unit tests in Debug.
- One structural fix. The header of `checks.sh`, `README.md` and the self-tests follow it.

## Acceptance

- `scripts/checks.sh <worktree> --ios` exits 0 on the goal's branch.
- The three tests pass in Release with the limits they have today, and none of them is skipped because it fails in Debug
  for a real reason.
- `## Result` names the cause of each failure with its evidence, and the reason for the chosen fix.

## Out of scope

- Which merge checks build the iOS app: `ios-build-in-main-check`.

## Result

`checks.sh --ios` can pass again. None of the three failures was a defect that
Release hides.

- `testAdvancePlayerStatusesDoesNotAllocate`,
  `testWaterContactStepDoesNotAllocate`: the 600 allocations were the test's own
  `for _ in 0..<600`. An unoptimized `for`-in over a range allocates once per
  element: a standalone file with an empty loop counts 600 at `-Onone` and 0 at
  `-O`, and a `while` loop counts 0 in both. In the water test, lldb showed
  `malloc` under `IndexingIterator.next()` called from the test's closure, not
  from the core. Both now count a `while` loop, the rule already written at
  `CalibrationSink.fill`, and still expect 0 in Debug and Release.
- `testFiveThousandTicksIdleCaveCompletes`: its CPU budget is calibrated in
  Release. On the same machine, minutes apart, Release took 2.8 to 2.9 s and Debug
  4.7 to 4.9 s against the 4 s limit; busier Debug runs took up to 5.5 s, one
  quieter run 3.7 s. A profile of the Debug run showed no assert work, only
  runtime calls of unspecialized generics, so the cause is taken to be the
  missing whole-module optimization. The two CPU limits (2 ms, 4 s) are now
  asserted in Release only, as `assertInstructions` in that file already does.
  Debug still checks the outcome and the tick count.

`--ios` keeps Debug. It is the one scripted check that runs the package tests
with the `assert` and `#if DEBUG` checks of `Sources/` on; the header of
`checks.sh` now says so. The git history gives no reason for Debug there.
Rejected: moving `--ios` to Release, which would give those checks up, and
raising the limits.

Short chain: complexity 4, no hard area, three test files and a script comment.

Verified on the branch: `checks.sh --ios` exits 0; the three tests pass in
Release and in Debug. Not verified: iOS on a device (simulator build only).

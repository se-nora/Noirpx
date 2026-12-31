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

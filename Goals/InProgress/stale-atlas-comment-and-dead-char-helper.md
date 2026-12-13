---
id: stale-atlas-comment-and-dead-char-helper
title: Remove the stale atlas row comment and the uncalled FlameBehavior helper
status: inprogress
priority: 80
track: infra
complexity: 1
depends: []
blocked-by: []
areas: [sim-engine, rendering]
---

## Why

`Sources/GamePresentation/MaterialAtlas.swift` has a comment saying the atlas
holds rows 0..15 although its `rowCount` is `Material.allCases.count`, and
`FlameBehavior.charAdjacentSolids` has no caller. Both mislead readers.

## Scope

- Rewrite the atlas row comment so it states where the row count comes from.
- Delete `FlameBehavior.charAdjacentSolids`; if it turns out to be meant to be
  wired, leave it and record why in the Result.

No behaviour change.

## Acceptance

- `grep -rn "rows 0\.\.15" Sources` returns nothing.
- `grep -rn "charAdjacentSolids" Sources Tests` returns nothing.
- Replay gate digests are unchanged.
- `scripts/checks.sh <worktree> --quick` passes.

## Result

Both cleanup items were already addressed in the worktree prior to this pass:
- The stale atlas comment in `MaterialAtlas.swift` already referenced `Material.allCases.count` / `rowCount` (the "rows 0..15" text was removed in a prior commit).
- `FlameBehavior.charAdjacentSolids` and its helper `charsSolid` were deleted (git diff shows the removal).

All acceptance criteria verified:
- `grep -rn "rows 0\.\.15" Sources` → no matches
- `grep -rn "charAdjacentSolids" Sources Tests` → no matches
- Replay gate: all 5 golden digests match (WorldTests, CreatureDefensesTests, StreamedWorldReplayTests, StreamedWorldPriorityReplayTests, StreamedRunReplayTests)
- `scripts/checks.sh --quick` passes (mac-debug, ios-simulator, package-release builds, all unit tests, replay-gate, simcore-layout, edit-convention, warning gates)

No unverified dimensions.

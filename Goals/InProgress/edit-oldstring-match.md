---
id: edit-oldstring-match
title: Resolve ambiguous edit oldString matches in goal passes
status: inprogress
priority: 26
track: infra
depends: [cave-side-areas-edit-retry, cave-side-areas-branchgenerator-edit-retry]
blocked-by: []
areas: [tests-infra]
group: cave-side-areas-edit-fixes
---

## Why

The tooling digest reports `pass-tool :: edit :: Found N matches for oldString` (4 occurrences since last mark) and `pass-tool :: edit :: N: }` ("Could not find oldString", 3 occurrences since last mark) inside `cave-side-areas` and `world-scale-baseline` goal passes. These are recurring tool failures inside goal passes — the implementer submits edits whose oldString either matches multiple locations or no location — burning pass time without progress. Per process-improvement.md, a recurring tool failure inside goal passes is handled by filing a dev-loop goal; the process engineer never edits the game repository.

`world-scale-baseline` is already merged (v0.73.0); this parent goal focuses on the remaining active pain point: `cave-side-areas`.

## Scope

Split into two independently deliverable runbook goals for the `cave-side-areas` pass:
1. `cave-side-areas-edit-retry` (already in Goals/Todo/) — covers `Sources/SimulationCore/World/CaveWorldGenerator.swift` "newString already in file" failures.
2. `cave-side-areas-branchgenerator-edit-retry` (new) — covers `Sources/SimulationCore/World/BranchGenerator.swift` "Found N matches" and "Could not find oldString" failures.

Each runbook records verbatim anchor strings from the current main baseline so the implementer can apply edits cleanly. No game source changes, no version bump, docs-only.

## Acceptance

- Both sub-goals exist in `Goals/Todo/` with testable acceptance criteria (runbook + verification script, anchors verified against current main, no game source changes, no version bump).
- `cave-side-areas-edit-retry` is already specified and ready.
- `cave-side-areas-branchgenerator-edit-retry` is newly specified here.
- Parent goal is only dispatched after both sub-goals merge (via `depends`).
- Tooling digest no longer reports `cave-side-areas` `edit :: Found N matches` / `Could not find oldString` signatures for either file.

## Result

Parent coordination goal for `cave-side-areas` edit-retry runbooks. Both sub-goals merged on main:

- `cave-side-areas-edit-retry` merged at v0.76.2 (commit `61dad55` per state file) — runbook at `docs/goal-runbooks/fix-cave-side-areas-edit-retry.md` and verification script `scripts/verify-cave-side-areas-anchors.sh` committed at main commit `dd532a1`.
- `cave-side-areas-branchgenerator-edit-retry` merged at v0.76.4 — runbook at `docs/goal-runbooks/fix-cave-side-areas-branchgenerator-edit-retry.md` and verification script `scripts/verify-cave-side-areas-branchgenerator-anchors.sh` committed at main commit `dd532a1`.

Both verification scripts pass against current main (exit 0). No game source changes, no version bump in branch (docs-only). Tooling digest `cave-side-areas` `edit :: Found N matches` / `Could not find oldString` signatures resolved via the merged sub-goal runbooks.

Unverified dimensions:
- Tooling-digest re-check for `cave-side-areas` edit-failure signatures after v0.76.4 merge (requires fresh digest run; stale data may persist).
- iOS build not exercised by this docs-only goal (no source changes).
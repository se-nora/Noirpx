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
---
id: cave-side-areas-branchgenerator-edit-retry
title: Fix implementer edit failures in cave-side-areas pass against BranchGenerator.swift (Found N matches / Could not find oldString)
status: inprogress
priority: 25
track: docs-infra
depends: []
blocked-by: []
areas: [tests-infra]
group: cave-side-areas-edit-fixes
---

## Why

The tooling digest reports `pass-tool :: edit :: Found N matches for oldString` and `pass-tool :: edit :: N: }` ("Could not find oldString") inside the `cave-side-areas` goal pass (session ses_df372c1e1ffeqrUCUEEWKjjZ9O), against `Sources/SimulationCore/World/BranchGenerator.swift`. These are recurring tool failures inside a goal pass — the implementer submits edits whose oldString either matches multiple locations or no location — burning pass time without progress. Per process-improvement.md, a recurring tool failure inside goal passes is handled by filing a dev-loop goal; the process engineer never edits the game repository.

## Scope

Game-repository editing tooling behavior inside goal passes, specifically the implementer's edit application in `cave-side-areas` against `Sources/SimulationCore/World/BranchGenerator.swift`. Create a pre-read-verified edit-anchor runbook following the established pattern of `fix-cave-side-areas-edit-retry.md`, `fix-levitation-edit-failures.md`, and `fix-steam-liquid-edit-failures.md`. The runbook records verbatim anchor strings copied from the current main baseline so the parent `cave-side-areas` pass can apply its edits cleanly and skip any edit whose newString is already present.

## Acceptance

- `docs/goal-runbooks/fix-cave-side-areas-branchgenerator-edit-retry.md` exists and is non-empty.
- Every verbatim anchor string matches the current `Sources/SimulationCore/World/BranchGenerator.swift` on main (verified by `scripts/verify-cave-side-areas-branchgenerator-anchors.sh`).
- `git diff main -- Sources/` is empty after merge (no game source changes).
- `git diff main -- Tests/` is empty after merge (no test changes).
- `MARKETING_VERSION` is unchanged across Debug and Release (docs-only; no version bump).
- `scripts/checks.sh --quick` passes (regression on `edit-convention-check.sh`).
- Tooling digest (`toolreview.py list`) no longer reports the `cave-side-areas` `edit :: BranchGenerator.swift` `Found N matches` / `Could not find oldString` signature.

## What this goal does NOT do

- No change to `Sources/SimulationCore/World/BranchGenerator.swift` on main or in this worktree.
- No change to any game source or `Tests/` file (`git diff main...HEAD -- Sources/` empty at merge; `git diff main...HEAD -- Tests/` empty at merge).
- No gameplay or simulation change (only anchors are recorded; `BranchGenerator.swift` behavior is untouched).
- No version bump (this goal is docs-only, no visual/gameplay effect; `MARKETING_VERSION` unchanged by this goal).
- No loop-machinery or implementer-agent edits (`autoloop.sh`, `goalq.py`, `toolreview.py` untouched).
- No no-op `edit` calls.
- The parent `cave-side-areas` pass owns any actual `BranchGenerator.swift` edits; this runbook only records the verbatim anchors from the current main baseline so those parent-pass edits apply cleanly.

## What the parent `cave-side-areas` pass must still do

Re-run its edit operations on `BranchGenerator.swift` using these verbatim anchors (not stale line numbers or text from prior commits). Re-read `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/BranchGenerator.swift` fresh before every edit and copy `oldString` exactly. Before each edit, search the fresh read for `newString`; if `newString` is already present, skip the edit rather than re-applying it (AGENTS.md conventions rule #3). After a failed edit, re-read before retrying (rule #5). No `oldString == newString` no-op edits.
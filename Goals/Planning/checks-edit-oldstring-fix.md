---
id: checks-edit-oldstring-fix
title: Fix edit oldString mismatch in scripts/checks.sh Release launch check
status: planning
priority: 35
complexity: 1
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The tooling digest reports `pass-tool :: edit :: Could not find oldString in .../revert-hud-error-release-launch-direct-commit/scripts/checks.sh. It must match exactly, including whitespace and indentation.` (3 occurrences since last mark, all inside one goal pass, hard: false). The implementer's edit oldString did not match the actual file content in `scripts/checks.sh`, burning pass time without progress. This is game-repository tooling (`scripts/checks.sh`), handled by filing a dev-loop goal; the process engineer never edits the game repository. A verbatim-anchor runbook (following the `cave-side-areas-edit-retry` pattern) will let implementers pre-read and copy exact strings so edits apply cleanly.

## Scope

**In scope:**
- Create `docs/goal-runbooks/fix-checks-edit-oldstring.md` with verbatim anchor strings copied from current main `scripts/checks.sh`
- Include self-check grep table and mandatory pre-read mandate (AGENTS.md conventions)
- Add verification script `scripts/verify-checks-anchors.sh` that validates anchors against current main
- Update the goal file with testable Acceptance criteria
- Move goal from Goals/Planning/ to Goals/Todo/

**Out of scope:**
- Any change to `scripts/checks.sh` behavior or content (no gameplay, build, or test logic changes)
- Any change to loop machinery (`autoloop.sh`, `goalq.py`, `toolreview.py`, prompts, agents)
- Any change to `Sources/` or `Tests/`

## Acceptance

- `docs/goal-runbooks/fix-checks-edit-oldstring.md` exists with verbatim anchors covering every unique edit target in `scripts/checks.sh`
- Self-check grep table runs against current main `scripts/checks.sh` and all counts/line numbers match
- Verification script `scripts/verify-checks-anchors.sh` exists, is executable, and exits 0 against current main
- `git diff main -- scripts/checks.sh` is empty (no source changes)
- `git diff main -- Sources/` and `git diff main -- Tests/` are empty
- Goal file moved to Goals/Todo/ with `status: todo`
- `python3 /Users/nora/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py validate` passes
- `scripts/checks.sh --quick` passes on the branch (no regression)

## Re-validate

Moved back to Planning because the goal file is out of date with the code.
The refinement pass must re-validate it against current `main` before it
returns to Todo: check whether the work is already delivered, rewrite Scope
and Acceptance to what is actually left, and set `complexity` again. If
nothing is left, drop it (`Goals/Dropped/<yyyy-MM-dd>.<id>.md` with a
`## Drop reason`) and remove it from its parent's `depends` in the same merge.

Found during the 2026-12-04 queue review:
- `docs/goal-runbooks/fix-checks-edit-oldstring.md` and `scripts/verify-checks-anchors.sh` already exist on main. Likely delivered.

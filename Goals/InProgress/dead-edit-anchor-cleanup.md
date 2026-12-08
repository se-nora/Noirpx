---
id: dead-edit-anchor-cleanup
title: Remove the one-off edit-anchor runbooks and their verify scripts
status: inprogress
priority: 35
complexity: 1
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The files under `docs/goal-runbooks/` and the `scripts/verify-*-anchors.sh`
scripts are one-off aids for goal passes that are finished. They are verbatim
snapshots of source and script files, so they go stale on any later edit
(`scripts/verify-checks-anchors.sh` already fails), and a later agent can be
misled by them. Nothing runs them. The standing protection against edit
mismatches is "File Editing Conventions" in `AGENTS.md`,
`docs/agent-editing-conventions.md`, and `scripts/edit-convention-check.sh`.
This keeps the repository's tooling truthful; there is no player-visible change.

## Scope

**In scope:**
- Delete the 8 files in `docs/goal-runbooks/`:
  `digging-spells.md`, `fix-cave-room-size-distribution-edits.md`,
  `fix-cave-side-areas-branchgenerator-edit-retry.md`,
  `fix-cave-side-areas-edit-retry.md`, `fix-checks-edit-oldstring.md`,
  `fix-levitation-edit-failures.md`, `fix-steam-liquid-edit-failures.md`,
  `simcore-file-layout.md`
- Delete the 4 scripts: `scripts/verify-cave-anchors.sh`,
  `scripts/verify-cave-side-areas-anchors.sh`,
  `scripts/verify-cave-side-areas-branchgenerator-anchors.sh`,
  `scripts/verify-checks-anchors.sh`

**Out of scope:**
- `scripts/checks.sh`, `scripts/edit-convention-check.sh`, `AGENTS.md`,
  `docs/agent-editing-conventions.md`
- `Sources/`, `Tests/`, and loop machinery
- History: mentions in `Goals/` stay as they are

## Acceptance

- `git ls-files docs/goal-runbooks 'scripts/verify-*-anchors.sh'` prints nothing
- `git grep -nE 'goal-runbooks|verify-[a-z-]+-anchors' -- . ':!Goals'`
  prints nothing
- `git diff main...HEAD -- Sources Tests scripts/checks.sh scripts/edit-convention-check.sh`
  is empty
- `scripts/checks.sh <worktree> --quick` passes
- `python3 ~/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py validate --ref agent/dead-edit-anchor-cleanup`
  passes

## Result

Deleted 12 stale files: 8 goal-runbooks in `docs/goal-runbooks/` and 4 verify scripts in `scripts/`. All acceptance criteria verified:
- `git ls-files` shows no remaining files in those paths
- `git grep` finds no external references outside Goals/
- `git diff main...HEAD` shows only the 12 deletions, no changes to Sources/, Tests/, or protected scripts
- `scripts/checks.sh --quick` passes (warning gate, unit tests, simcore-layout, edit-convention, replay-gate, showcase-videos self-test all green)
- `goalq.py validate` passes

No unverified dimensions — pure cleanup with no gameplay, rendering, or simulation changes.

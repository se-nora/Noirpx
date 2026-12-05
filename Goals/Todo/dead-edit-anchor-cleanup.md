---
id: dead-edit-anchor-cleanup
title: Remove the one-off edit-anchor runbooks and their verify scripts
status: todo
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
- Delete the one line in `vertical-shaft-generation-spec.md` that asks for
  `scripts/verify-cave-anchors.sh` to be updated

**Out of scope:**
- `scripts/checks.sh`, `scripts/edit-convention-check.sh`, `AGENTS.md`,
  `docs/agent-editing-conventions.md`
- `Sources/`, `Tests/`, and loop machinery
- History: mentions in `Goals/` and `state/journal.local.md` stay as they are
- Any other change to the root-level spec files

## Acceptance

- `git ls-files docs/goal-runbooks 'scripts/verify-*-anchors.sh'` prints nothing
- `git grep -nE 'goal-runbooks|verify-[a-z-]+-anchors' -- . ':!Goals' ':!state'`
  prints nothing
- `git diff main...HEAD --numstat -- vertical-shaft-generation-spec.md` shows
  0 lines added and 1 line deleted
- `git diff main...HEAD -- Sources Tests scripts/checks.sh scripts/edit-convention-check.sh`
  is empty
- `scripts/checks.sh <worktree> --quick` passes
- `python3 ~/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py validate --ref agent/dead-edit-anchor-cleanup`
  passes

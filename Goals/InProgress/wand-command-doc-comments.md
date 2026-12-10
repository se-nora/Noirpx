---
id: wand-command-doc-comments
title: Wand command doc comments name the run as the wand's owner
status: inprogress
priority: 80
complexity: 1
track: infra
depends: []
blocked-by: []
areas: [simulation-worker]
runner: claude
---

## Why

`AppleHost/InputSlot.swift` describes `.discardWandEdit(preEditWand:)` as
"restores pre-edit wand on worker" and `.commitWandEdit` as committing "to
authoritative wand". In a Cave Run, `CaveRun.wands[0]` owns the slots and
selected slot: commit changes the run first, and discard ignores the payload and
re-aligns the controller with the run. Only a streamed run still uses
`preEditWand`. The comments send readers to the wrong owner.

## Scope

- Rewrite the two doc comments on `SimulationCommand.commitWandEdit` and
  `.discardWandEdit` in `AppleHost/InputSlot.swift` to say: in a Cave Run the
  run owns the wand (commit writes the run, then the worker mirrors; discard
  ignores the payload and restores from the run); a streamed run acts on the
  worker's `WandController` and uses `preEditWand`.
- README.md's sentence listing the hosted suites `scripts/checks.sh --full`
  runs (around README.md:255) names five suites; add
  `WorkerWandOwnershipTests` (the run owns the active wand, the worker mirrors
  its slots) so it matches `scripts/checks.sh`.
- No code, payload or behavior change.

## Acceptance

- `grep -n "restores pre-edit wand on worker" AppleHost/InputSlot.swift`
  returns nothing.
- `grep -n "CaveRun" AppleHost/InputSlot.swift` shows the new wording on both
  commands.
- `grep -n "WorkerWandOwnershipTests" README.md` returns the suite list line.
- `git diff --stat main` touches only `AppleHost/InputSlot.swift` and
  `README.md`.
- `scripts/checks.sh <worktree> --quick` passes; macOS app builds.
- Showcase: none, docs-only comment change.

## Result

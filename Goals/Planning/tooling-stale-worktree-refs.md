---
id: tooling-stale-worktree-refs
title: Fix stale worktree references in verification scripts
status: planning
priority: 70
track: infra
depends: []
areas: [tests-infra, tooling]
---

## Why

Tooling review (2026-12-09T16:56:06+0100) found multiple `pass-shell` failures from verification scripts referencing stale/removed worktree paths:

1. `pass-shell :: exit 1 sh :: error: unknown base ref: no-such-ref` — `scripts/showcase-videos.sh` passed `no-such-ref` as base ref
2. `pass-shell :: exit 2 git :: ugrep: warning: /Users/nora/Noirpx-worktrees/save-corrupted-handling-redcheck/Sources/GamePersistence/SaveStore.swift: No such file or directory` — redcheck worktree path missing
3. `pass-shell :: exit 1 cat :: cat: /Users/nora/Noirpx-worktrees/save-slots-ui-pause-gui-verify/.goal/spec.md: No such file or directory` — stale verification worktree
4. `pass-shell :: exit 1 git :: ls: /Users/nora/Noirpx-worktrees/save-corrupted-handling-redcheck/Tests/GamePersistenceTests: No such file or directory` — redcheck worktree path missing
5. `pass-shell :: exit 1 mkdir :: ls: /Users/nora/Noirpx-worktrees/phased-replay-suite-verification/.goal: No such file or directory` — stale verification worktree
6. `pass-shell :: exit 128 grep :: cp: /Users/nora/Noirpx-worktrees/sandbox-border-sanctuary-wall-redcheck/Tests/SandboxScenariosTests/SandboxRunnerTests.swift: No such file or directory` — redcheck worktree path missing

These are one-off verification script failures from stale `-redcheck` and `-gui-verify` worktrees that no longer exist. The scripts need to handle missing worktrees gracefully or be updated to use current worktree discovery.

## Scope

- `scripts/showcase-videos.sh` — validate base ref exists before use; fail fast with clear message
- Verification scripts (`scripts/checks.sh`, goal-specific verify scripts) — check worktree exists before cd/ls/cat; skip or report missing cleanly
- Redcheck/gui-verify worktree handling — ensure cleanup or existence check before referencing paths
- Add worktree existence guard to common verification helpers

## Acceptance

- `scripts/showcase-videos.sh` with non-existent base ref exits with clear error (not `error: unknown base ref`)
- `scripts/checks.sh` and verification scripts never crash on missing worktree paths; missing worktree reported as "worktree not found" not "No such file or directory"
- Tooling review digest shows 0 actionable `pass-shell :: exit 1/2 :: No such file or directory` / `unknown base ref` findings from verification scripts
- Existing verification passes still run and produce evidence

## Exploration note (2026-12-09, for the refinement pass)

Filed as the process pass requested; check these points before sharpening it.
Two of the named scripts already behave as the acceptance asks on main:

- `scripts/checks.sh:32` checks the worktree with `[ -d "$wt" ]` and exits 1
  with `error: worktree not found: <path>`.
- `scripts/showcase-videos.sh:43` checks the base ref with `git rev-parse
  --verify` and exits 2 with `error: unknown base ref: <ref>`. Finding 1 is
  probably `scripts/test-showcase-videos.sh:186`, which passes `no-such-ref`
  on purpose to test that error path. It is not a defect.
  The first acceptance line ("not `error: unknown base ref`") would replace
  a message that is already clear and tested. Refinement should confirm or
  reword that line.

Findings 2-6 come from ad-hoc agent commands (`cat`, `ls`, `cp`, `grep`)
on `-redcheck`/`-gui-verify`/`-verification` worktrees that
`prune-worktrees.sh` had already removed. They do not come from a repository
script. The likely fix is in the loop, outside this repository: when those
worktrees get removed, and how a later pass learns that one is gone. If so,
drop this goal and point the process pass there.

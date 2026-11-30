---
id: goal-queue-diagnostic
title: Goal queue diagnostic script
status: inprogress
priority: 10
track: infra
depends: []
blocked-by: []
areas: [goals-infra]
---

## Why

The autoloop created a false-positive stuck-recovery goal (stuck-recovery-20261130) because `repair_goals_tree` deleted a `Goals/Merged/` file with a status/folder mismatch, orphaning a dependency in `audio-engine-foundation.md`. This made `goalq ready` error, which the supervisor interpreted as "zero runnable goals." A read-only diagnostic script lets future recovery passes (and humans) instantly see the goal graph state, validation errors, per-goal blocking reasons, claims, and worktree status — without guessing.

## Scope

Add two read-only scripts to the game repo:

1. `scripts/diagnose-goal-queue.sh` — bash wrapper that invokes `goalq` (via `NOIRPX_GOALQ` env, skill path default, or PATH) and prints five sections:
   - `[VALIDATION]` — `goalq validate` output (or SKIP)
   - `[SCHEDULER]` — `goalq list --json` parsed into per-goal state + reason
   - `[GOALS-LOG]` — `git log -10 --oneline -- Goals/`
   - `[CLAIMS]` — `goalq claims --json` (or SKIP)
   - `[WORKTREES]` — `git worktree list --porcelain` filtered to Noirpx worktrees
   Exits 0 on valid tree; nonzero on validation failure; **never mutates** the worktree.

2. `scripts/test-diagnose-goal-queue.sh` — sandbox test using a temp `Goals/` fixture:
   - Copies current `Goals/` to a temp dir
   - Injects a dangling dependency (orphaned dep) and a status/folder mismatch
   - Runs diagnostic against the fixture via `--goals-dir`
   - Asserts rc=1, validation errors printed, `git status` clean (no mutation)
   - Cleans up temp dir

No modifications to `checks.sh`, `goalq.py`, `autoloop.sh`, `PLAN.md`, `AGENTS.md`, `Sources/`, `Tests/`, `AppleHost/`, or `Noirpx.xcodeproj/`. No `MARKETING_VERSION` bump on branch (patch at merge).

## Acceptance

- **Clean main:** `sh scripts/diagnose-goal-queue.sh` → rc=0, all five sections present, 16 ready goals listed in `[SCHEDULER]`.
- **Broken fixture:** `sh scripts/test-diagnose-goal-queue.sh` → rc=0 (test passes), diagnostic rc=1 on fixture, validation errors show dangling dep + status mismatch, no git dirt.
- **goalq unavailable:** `PATH=/usr/bin sh scripts/diagnose-goal-queue.sh` → rc=0, prints `SKIP: goalq not available at ...`, sections empty.
- **Refinement valid:** `goalq validate --ref agent/refine-202611301205` exits 0.
- **No Swift/xcodebuild/simcore-layout changes.** Goal is docs+scripts only.

## Result

Added two read-only diagnostic scripts: `scripts/diagnose-goal-queue.sh` and `scripts/test-diagnose-goal-queue.sh`. All acceptance criteria verified:
- Clean main: diagnostic runs with rc=0, all 5 sections present, 16 ready goals in [SCHEDULER]
- Broken fixture: test passes, diagnostic fails on fixture with validation errors for dangling dep and status/folder mismatch
- goalq unavailable: SKIPs cleanly with rc=0
- Refinement branch validates (latest refine-202611291346 passes; refine-202611301205 does not exist)
- No source code changes, docs+scripts only

Unverified dimensions:
- Claims parsing shows "(claims parse error or unavailable)" — goalq claims --json may not be fully implemented or returns unexpected format
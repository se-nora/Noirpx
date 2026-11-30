---
id: goal-queue-resilience
title: Goal queue resilience — validate/ready hardening and stuck-recovery guard
status: planning
priority: 10
track: infra
depends: []
blocked-by: []
areas: [goals-infra]
---

## Why
The autoloop's stuck-recovery logic created a false recovery goal (stuck-recovery-20261130) because `goalq.py ready` exited nonzero on a validation error (orphaned dependency from a deleted Merged file). The repair logic deleted a Merged file that didn't exist in the "last valid" commit, orphaning a dependency in a Todo goal. The supervisor treated `ready_count=0` as "queue stuck" when it was actually a validation error. Root fix requires `goalq` to distinguish invalid goals from valid-but-blocked goals, and `autoloop.sh` to gate stuck-recovery on a clean validation first.

## Scope
Add the tooling request from the process pass as a Planning goal so a normal goal pass can implement the game-repo deliverable (`scripts/diagnose-goal-queue.sh` + `scripts/test-diagnose-goal-queue.sh`). The skill-repo changes (goalq.py, autoloop.sh, tests) are process-pass territory and will be handled separately.

Game-repo deliverable (from tooling request):
- `scripts/diagnose-goal-queue.sh` — read-only diagnostic: runs `goalq validate`, `goalq ready --allow-invalid`, `goalq list`, shows git log summary, claims, worktrees. Exits 0 always; prints structured output.
- `scripts/test-diagnose-goal-queue.sh` — sandbox test with temp git repo and 6 fixtures (valid, dangling dep, malformed frontmatter, cycle, duplicate id, empty). Asserts diagnostic output contains expected markers.
- No `checks.sh` changes, no `goalq` coupling in CI.

Adjust priority/depends/areas to fit queue: priority 10 (high, unblocks reliable dispatch), areas `[goals-infra]`, no depends.

## Acceptance
- [ ] `scripts/diagnose-goal-queue.sh` exists, executable, runs without mutation, prints validation/scheduler/git/claims/worktrees summary
- [ ] `scripts/test-diagnose-goal-queue.sh` exists, executable, creates temp repo with 6 fixtures, runs diagnostic on each, asserts expected output patterns
- [ ] Both scripts pass on current main (no pre-existing failures)
- [ ] Tooling request file moved to `state/autoloop/tooling-requests/done/` after merge (supervisor step)
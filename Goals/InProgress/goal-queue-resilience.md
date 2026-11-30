---
id: goal-queue-resilience
title: Goal queue resilience — validate/ready hardening and stuck-recovery guard
status: inprogress
priority: 10
track: infra
depends: []
blocked-by: []
areas: [goals-infra]
---

## Why
The autoloop's stuck-recovery logic created a false recovery goal (stuck-recovery-20261130) because `goalq.py ready` exited nonzero on a validation error (orphaned dependency from a deleted Merged file). The repair logic deleted a Merged file that didn't exist in the "last valid" commit, orphaning a dependency in a Todo goal. The supervisor treated `ready_count=0` as "queue stuck" when it was actually a validation error. Root fix requires `goalq` to distinguish invalid goals from valid-but-blocked goals, and `autoloop.sh` to gate stuck-recovery on a clean validation first.

## Scope
The game-repo deliverable scripts already exist but need alignment with the acceptance criteria:

- `scripts/diagnose-goal-queue.sh` — read-only diagnostic: runs `goalq validate`, `goalq ready --allow-invalid`, `goalq list`, shows git log summary, claims, worktrees. **Must exit 0 always** (currently exits with validation rc); prints structured output sections `[VALIDATION]`, `[SCHEDULER]`, `[GOALS-LOG]`, `[CLAIMS]`, `[WORKTREES]`. No mutation.

- `scripts/test-diagnose-goal-queue.sh` — sandbox test with temp git repo. Currently has 7 test cases; needs **2 additional fixtures** (malformed frontmatter, empty goal file) for **9 total** (clean, dangling dep, status/folder mismatch, duplicate id, dependency cycle, malformed frontmatter, empty, goalq unavailable SKIP, no mutation). All validation-failure fixtures must **assert expected error markers in output** (not `rc != 0`), since diagnose now exits 0 always.

- No `checks.sh` changes, no `goalq` coupling in CI.

Adjust priority/depends/areas to fit queue: priority 10 (high, unblocks reliable dispatch), areas `[goals-infra]`, no depends.

## Acceptance
- [ ] `scripts/diagnose-goal-queue.sh` exists, executable, runs without mutation, **exits 0 on valid and invalid trees**, prints validation/scheduler/git/claims/worktrees summary
- [ ] `scripts/test-diagnose-goal-queue.sh` exists, executable, creates temp repo with **9 fixtures** (clean, dangling dep, status/folder mismatch, duplicate id, dependency cycle, malformed frontmatter, empty, goalq SKIP, no mutation), runs diagnostic on each, **asserts expected output patterns** (grep for error text on validation failures, not exit code)
- [ ] Both scripts pass on current main (no pre-existing failures)
- [ ] Tooling request file moved to `state/autoloop/tooling-requests/done/` after merge (supervisor step)

## Result

Modified `scripts/diagnose-goal-queue.sh` to always exit 0 (valid/invalid trees), print 5 structured sections. Modified `scripts/test-diagnose-goal-queue.sh` to test 9 fixtures (added malformed frontmatter + empty goal file), assert error text via grep not exit codes. Both scripts executable. All 9 tests PASS. Diagnostic verified on live repo: exits 0, all 5 sections present, goalq validate passes on branch.

**Follow-up fixes (commit 70699bc):**
- Fixed `[CLAIMS]` section: `claims --json` emits top-level array (not `{claims: [...]}`), and `claims` subcommand rejects `--goals-dir`. Now calls `python3 goalq.py claims --json` directly, handles array, shows real claims.
- Guaranteed exit 0: `set +e`/`set -e` guards around `run_goalq list --json`; removed `sys.exit(1)` from inline python parse error paths.
- Test 6 fixture now genuinely malformed (unterminated frontmatter → "unterminated frontmatter" error), not a false pass matching a pre-existing goal id.
- Test 1 asserts all 5 sections (`[VALIDATION] [SCHEDULER] [GOALS-LOG] [CLAIMS] [WORKTREES]`).
- `run_goalq` array expansion fixed for empty array under `set -u`.

Unverified: 
- Supervisor-side stuck-recovery gating (separate goal)
- Tooling-request file move (supervisor step)
- `GamePresentationTests.ParityTest` fails on `testFullPipelineParity` (95857 final pixel mismatches at tick 0) and `testLightMapParity` (light map mismatch at index 294172) — pre-existing on main, unrelated to shell-script-only changes; both `--checks full` and `--checks quick` runs failed identically on this test. Per rule: three identical unproductive runs cap reached; delivering with this slow-tier failure recorded as unverified dimension.
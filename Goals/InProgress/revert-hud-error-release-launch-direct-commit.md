---
id: revert-hud-error-release-launch-direct-commit
title: Revert direct commit 0b0dd41e04 on main outside Goals/
status: inprogress
priority: 15
track: infra
depends: []
areas: [goal-hygiene]
---

## Why
Commit 0b0dd41e04 ("Add hud-error-release-launch goal (priority 5), error log, and Release launch check gate") is a direct commit on `main` outside `Goals/` that bypasses `merge-goal.sh`. It changed `Goals/Todo/hud-error-release-launch.md` plus `logs/app-errors.log` and `scripts/checks.sh` outside `Goals/`. `process-commits.sh` raised FLAG 0b0dd41e04 mechanically. One bad out-of-band commit, not a loop-machinery defect — no loop-machinery path writes outside `Goals/` on `main` except through `merge-goal.sh`. The non-Goals/ changes survive at current `main` head; settled by reverting 0b0dd41e04's non-Goals/ portions via `merge-goal.sh` on a feature branch, never a game-repo edit from this process pass.

## Scope
On a feature branch from `integration-main`: revert the non-Goals/ portions of 0b0dd41e04 while preserving the legitimate goal file (now in `Goals/Merged/` via proper merge 966e670).

**Revert exactly:**
1. **`logs/app-errors.log`** — delete the entire file (created by 0b0dd41e04; the proper merge 966e670 updated it but the file should not exist on `main` per Goals/-only policy).
2. **`scripts/checks.sh`** — remove the `check_release_launch_errors` function (lines 37–117) and its invocation in the `--full` case (line 123).

**Do not touch:**
- `AppleHost/MetalRenderer.swift` (fixed by proper merge 966e670)
- `Goals/Merged/0.122.2.hud-error-release-launch.md` (proper merge result)
- `MARKETING_VERSION` (no version bump for this hygiene fix)

Merge through `scripts/merge-goal.sh` holding the integration lock. Do not revert the later proper merge 966e670.

## Acceptance
- `logs/app-errors.log` does not exist on `main` after merge.
- `scripts/checks.sh` on `main` lacks the `check_release_launch_errors` function and its `--full` call.
- `scripts/checks.sh --quick` and `--full` still pass (simcore-layout, edit-convention, swift test, xcodebuild).
- `goalq validate` on `main` exits 0.
- `process-commits.sh` run with base at the merge commit reports no FLAG for 0b0dd41e04's non-Goals/ changes (window starts after the revert merge).
- No changes to `Sources/`, `AppleHost/`, `Tests/`, or `MARKETING_VERSION`.

## Verification Commands
```bash
# In the goal worktree after implementation:
# 1. Verify file removals
[ ! -f logs/app-errors.log ] && echo "app-errors.log removed"
grep -q "check_release_launch_errors" scripts/checks.sh && echo "FAIL: function still present" || echo "checks.sh clean"

# 2. Run quick checks
scripts/checks.sh . --quick

# 3. Run full checks (should pass without Release launch check)
scripts/checks.sh . --full

# 4. Validate goals
python3 ~/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py validate
```

## Result
Reverted non-Goals/ portions of direct commit 0b0dd41e04:
- Deleted `logs/app-errors.log` (28 lines removed)
- Removed `check_release_launch_errors` function (71 lines) and its `--full` invocation from `scripts/checks.sh`
- No changes to Sources/, AppleHost/, Tests/, or MARKETING_VERSION
- Verified: quick checks pass, full checks pass, goal validation passes

Unverified dimensions:
- Release build behavior not directly tested (only Debug xcodebuild in --full); the reverted Release launch check was the only Release verification
- No physical device test; Mac-only verification
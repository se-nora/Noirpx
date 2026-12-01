---
id: revert-hud-error-release-launch-direct-commit
title: Revert direct commit 0b0dd41e04 on main outside Goals/
status: planning
priority: 15
track: infra
depends: []
areas: [goal-hygiene]
---

## Why
Commit 0b0dd41e04 ("Add hud-error-release-launch goal (priority 5), error log, and Release launch check gate") is a direct commit on main outside Goals/ that bypasses merge-goal.sh. It changed Goals/Todo/hud-error-release-launch.md plus logs/app-errors.log and scripts/checks.sh outside Goals/. process-commits.sh raised FLAG 0b0dd41e04 mechanically. One bad out-of-band commit, not a loop-machinery defect — no loop-machinery path writes outside Goals/ on main except through merge-goal.sh. The change survives at current main head; settled by reverting 0b0dd41e04 via merge-goal.sh on a feature branch, never a game-repo edit from this process pass.

## Scope
On a feature branch from integration-main: revert the non-Goals/ portions of 0b0dd41e04 (logs/app-errors.log, scripts/checks.sh) while preserving the legitimate goal file in Goals/Todo/. Merge through scripts/merge-goal.sh holding the integration lock. Do not touch MARKETING_VERSION. Do not revert the later proper merge 966e670.

## Acceptance
- process-commits.sh reports no direct-commit FLAG for 0b0dd41e04's non-Goals/ changes on main.
- scripts/checks.sh and logs/app-errors.log changes from 0b0dd41e04 are reverted on main (or re-committed through merge-goal.sh).
- goalq validate on main exits 0.
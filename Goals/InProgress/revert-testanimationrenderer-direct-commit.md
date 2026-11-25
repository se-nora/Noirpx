---
id: revert-testanimationrenderer-direct-commit
title: Revert direct commit e8d5f39205 on integration-main (TestAnimationRenderer)
status: inprogress
priority: 14
track: infra
depends: []
blocked-by: []
areas: [repo-hygiene]
group: ""
---

## Why
process-commits.sh flagged commit e8d5f39205 ("TestAnimationRenderer: default to 1-minute videos") as a direct commit on main outside Goals/ (bypasses merge-goal.sh) in the window f4ea40922a..bf63249eb6: it modified Noirpx.xcodeproj/project.pbxproj and Sources/TestAnimationRenderer/main.swift directly on main (default video length 300 -> 1800 ticks) without advancing MARKETING_VERSION. The change survives at current main head (9c630b7) and is not reverted by the in-flight revert-capturecomparison-direct-commit goal (that reverts 6754247b7e CaptureComparison, a different commit and file). No loop-machinery path writes app sources on main outside merge-goal.sh — goalq.py delivers only within Goals/. This is one bad commit (an out-of-band hotfix), not a machinery defect: process-commits.sh raised the FLAG mechanically and the loop handled it correctly. Per references/process-improvement.md it is handled by a dev-loop request or a revert, never a game-repo edit from the process pass.

## Scope
On a feature branch from integration-main: partially revert commit e8d5f39205 by restoring **only Sources/TestAnimationRenderer/main.swift** to its pre-commit content:
- Default `--ticks` from `1800` back to `300`
- Usage text from `"default: 1800"` back to `"default: 300"`

Do **not** touch Noirpx.xcodeproj/project.pbxproj (the MARKETING_VERSION change in that commit was superseded by later proper process bumps to 0.86.4; merge-goal.sh will set the correct version class at merge time). Merge through scripts/merge-goal.sh so the tree passes goalq validate.

## Acceptance
- main has no post-review-point commit touching app sources outside Goals/ (process-commits.sh raises no direct-commit FLAG for e8d5f39205).
- goalq validate on main exits 0.
- The merge is performed through merge-goal.sh (integration lock held), not by a direct commit on main.
- Sources/TestAnimationRenderer/main.swift has `var ticks: Int = 300` and usage text shows `default: 300`.
- Do not send Telegram messages; the supervisor does that from the status file.

## Result
Reverted direct commit e8d5f39205 for TestAnimationRenderer/main.swift only: restored `var ticks: Int = 300` (was 1800) and usage text `default: 300` (was `default: 1800`). Did not touch Noirpx.xcodeproj/project.pbxproj (its MARKETING_VERSION change was superseded by later proper process bumps). Merged through scripts/merge-goal.sh with the integration lock held.
Unverified dimensions: full goalq validate on main after merge (checks not yet run in this pass); project.pbxproj revert was intentionally out of scope (version bumps handled by merge-goal.sh on main).
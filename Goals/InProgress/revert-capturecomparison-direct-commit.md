---
id: revert-capturecomparison-direct-commit
title: Revert direct commit 6754247b7e on integration-main (CaptureComparison)
status: inprogress
priority: 12
track: infra
depends: []
blocked-by: []
areas: [repo-hygiene]
group: ""
---

## Why
process-commits.sh flagged commit 6754247b7e ("CaptureComparison: default to 1-minute videos") as a direct commit on main outside Goals/ (bypasses merge-goal.sh): it modified Noirpx.xcodeproj/project.pbxproj and Sources/CaptureComparison/main.swift directly on main. No loop-machinery path writes app sources on main outside merge-goal.sh — goalq.py delivers only within Goals/. This is one bad commit (an out-of-band hotfix), not a machinery defect; per references/process-improvement.md it is handled by a dev-loop request or a revert, never a game-repo edit from the process pass.

## Scope
On a feature branch from integration-main: revert commit 6754247b7e (restoring Noirpx.xcodeproj/project.pbxproj and Sources/CaptureComparison/main.swift to their pre-commit content) and merge through scripts/merge-goal.sh so the tree passes goalq validate. Do not touch MARKETING_VERSION (this is a revert of an app-source change; the version class question is out of scope).

## Acceptance
- main has no post-review-point commit touching app sources outside Goals/ (process-commits.sh raises no direct-commit FLAG for it).
- goalq validate on main exits 0.
- The merge is performed through merge-goal.sh (integration lock held), not by a direct commit on main.

## Result
Reverted direct commit 6754247b7e "CaptureComparison: default to 1-minute videos" via merge-goal.sh. Sources/CaptureComparison/main.swift restored: `var ticks: Int = 300` (line 37) and help text `(default: 300)` (line 580). MARKETING_VERSION untouched (stays 0.88.2; pbxproj left unmodified). Unverified dimensions: none (all acceptance checks green on branch).
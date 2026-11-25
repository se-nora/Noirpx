<!-- filed 2026-11-25T15:42:10+0100; findings: - -->
---
id: revert-testanimationrenderer-direct-commit
title: Revert direct commit e8d5f39205 on integration-main (TestAnimationRenderer)
status: todo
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
On a feature branch from integration-main: revert commit e8d5f39205 (restoring Noirpx.xcodeproj/project.pbxproj and Sources/TestAnimationRenderer/main.swift to their pre-commit content) and merge through scripts/merge-goal.sh so the tree passes goalq validate. Do not touch MARKETING_VERSION (the revert itself is an app-source change; merge-goal.sh sets the version class at merge time).

## Acceptance
- main has no post-review-point commit touching app sources outside Goals/ (process-commits.sh raises no direct-commit FLAG for e8d5f39205).
- goalq validate on main exits 0.
- The merge is performed through merge-goal.sh (integration lock held), not by a direct commit on main.
- Do not send Telegram messages; the supervisor does that from the status file.

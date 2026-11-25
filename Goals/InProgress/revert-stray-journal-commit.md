---
id: revert-stray-journal-commit
title: Revert direct journal commit 7bd411f655 on integration-main
status: inprogress
priority: 13
track: infra
depends: []
blocked-by: []
areas: [repo-hygiene]
group: ""
---

## Why
process-commits.sh flagged commit 7bd411f655 ("journal: record sim-chunk-storage-array merge") as a direct commit on main outside Goals/ (bypasses merge-goal.sh): it modified state/journal.local.md in the game repo. No loop-machinery path writes state/ on main — goalq.py delivers only within Goals/, and the journal of record is the config repo's state/journal.local.md (goal passes append there after a merge; build_goal_prompt). sim-chunk-storage-array's merge (f00b17b1e7, version 0.83.0) is not recorded in the config journal either. This is one bad commit, not a machinery defect; per references/process-improvement.md it is handled by a dev-loop request or a revert, never a game-repo edit from the process pass.

## Scope
On a feature branch from integration-main: revert commit 7bd411f655 (restoring state/journal.local.md to its pre-commit content) and merge through scripts/merge-goal.sh so the tree passes goalq validate. No Sources/ or Tests/ changes; do not touch MARKETING_VERSION. Recording the sim-chunk-storage-array merge in the config repo journal is a config-repo follow-up, out of scope for this game-repo goal.

## Acceptance
- main has no post-review-point commit touching state/ outside Goals/ (process-commits.sh raises no direct-commit FLAG for it).
- goalq validate on main exits 0.
- The merge is performed through merge-goal.sh (integration lock held), not by a direct commit on main.
- Do not send Telegram messages; the supervisor does that from the status file.

## Result

Reverted commit 7bd411f655 ("journal: record sim-chunk-storage-array merge") on integration-main. state/journal.local.md is restored to its pre-commit content (the sim-chunk-storage-array journal entry added by 7bd411f655 was already reverted by commit 2347a03 on main; no Sources/ or Tests/ changes; MARKETING_VERSION untouched). Merged through scripts/merge-goal.sh with the integration lock held.
Unverified dimensions: none.
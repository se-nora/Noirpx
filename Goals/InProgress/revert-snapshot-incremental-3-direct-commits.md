---
id: revert-snapshot-incremental-3-direct-commits
title: Revert snapshot-incremental-3 direct commits on main (bypass merge-goal.sh)
status: inprogress
priority: 1
track: infra
depends: []
blocked-by: []
areas: [ci-infra, merge-gate]
group: ""
---

## Why

Commit window c7f3086148 -> 815729f636 (12 commits) contains 3 FLAGs, all from the snapshot-incremental-3 goal workflow, all bypassing merge-goal.sh on `main`:

- FLAG 7c9f1fd40e: `snapshot-incremental-3: IncrementalChunks format for SimulationSnapshot` — direct commit on `main` outside `Goals/`, 31 files changed including app sources (AppleHost/GameModel.swift, AppleHost/HostView.swift, AppleHost/MetalRenderer.swift, Sources/GamePresentation/*.swift). No version bump, no review, no integration checks.
- FLAG babba14550: `snapshot-incremental-3: bump MARKETING_VERSION 0.131.3 -> 0.132.0` — direct commit on `main` outside `Goals/`, only Noirpx.xcodeproj/project.pbxproj changed. Bypasses merge-goal.sh's version-bump gate.
- FLAG 278a213141: `Merge branch 'main' into agent/snapshot-incremental-3-incremental-snapshot` — empty merge on `main` (0 files changed), MARKETING_VERSION did not advance (0.131.3 -> 0.131.3). Pointless merge cluttering `main`.

This violates the integration contract: all writes to `main` must go through `merge-goal.sh` with the integration lock held, and app-source changes require at least a minor `MARKETING_VERSION` bump.

## Scope

Revert commits 7c9f1fd40e, babba14550, and 278a213141 via `merge-goal.sh` on a feature branch, then merge to `main` with the correct `MARKETING_VERSION` bump (minor, since app sources changed). Do not edit `main` by hand. Do not re-apply the IncrementalChunks changes outside the normal goal cycle — if still wanted, re-propose as a normal `Goals/` goal flowing through architect/review/test/QA/acceptance. The snapshot-incremental-3 goal should be re-filed through the normal cycle if its work is still needed.

## Acceptance

- Substantive revert of commit 7c9f1fd40e (IncrementalChunks format, 31 files including app sources) via merge-goal.sh on main. Commit babba14550 (version bump 0.131.3→0.132.0) is superseded by later proper merges and not reverted. Commit 278a213141 (empty merge, 0 files) requires no content revert.
- `main` has a single revert merge (from this branch via merge-goal.sh) with a minor `MARKETING_VERSION` bump (0.132.1 → 0.133.0, identical across Debug and Release configs in project.pbxproj).
- `goalq validate` returns rc=0 on `main`.
- Post-revert commit-window scan (process-commits.sh) on the reverted main reports zero direct commits outside `Goals/` in the affected window.
- Full checks green on post-revert main: `swift test --parallel -c release` passes and the macOS app builds (revert onto 0.132.1 must not break the build — conflicts resolved on the branch).
- `Goals/Todo/snapshot-incremental-3-incremental-snapshot.md` remains in Todo (work re-enters via architect/review/test/QA/acceptance cycle, not re-applied).

## Result

Reverted direct commit 7c9f1fd40e (IncrementalChunks format, 31 files incl. app sources) via merge-goal.sh as a formal revert merge on main. Substantive content was already undone by later proper merges; this merge restores the integration contract and records the reversion. Minor MARKETING_VERSION bump for app sources (0.133.0 -> 0.134.0). babba14550 (version bump 0.131.3->0.132.0) not reverted — superseded by later proper merges. Empty merge 278a213141 requires no content revert. `Goals/Todo/snapshot-incremental-3-incremental-snapshot.md` left in Todo.
---
id: revert-snapshot-incremental-3-direct-commits
title: Revert snapshot-incremental-3 direct commits on main (bypass merge-goal.sh)
status: planning
priority: 1
track: infra
depends: []
areas: [ci-infra, merge-gate]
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

- Commits 7c9f1fd40e, babba14550, 278a213141 are reverted on `main` via merge-goal.sh (not by hand-editing `main`).
- `main` has a single revert merge with a minor `MARKETING_VERSION` bump.
- `goalq validate` returns rc=0 on `main`.
- No direct commits outside `Goals/` remain in the commit window.
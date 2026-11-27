---
id: revert-creature-spawn-direct-commit
title: Revert direct commit 552548e0ac on main (CreatureSpawn pack placement optimization)
status: inprogress
priority: 10
track: infra
depends: []
areas: [ci-infra, merge-gate]
---

## Why

Commit 552548e0ac ("CreatureSpawn: optimize pack placement loops (local change)") is a direct commit on `main` outside `Goals/`, bypassing `merge-goal.sh`. It changed `Sources/SimulationCore/Session/CreatureSpawn.swift` with no version bump, no review, no integration checks. This violates the integration contract: all writes to `main` must go through `merge-goal.sh` with the integration lock held, and app-source changes require at least a minor `MARKETING_VERSION` bump. The commit was raised as FLAG 552548e0ac in the process commit window (base faf6f7c0ff -> head 5e6c93eaa7, 18 commits, 1 FLAG).

## Scope

Revert commit 552548e0ac via `merge-goal.sh` on a feature branch, then merge to `main` with the correct `MARKETING_VERSION` bump (minor, since app sources changed). Do not edit `main` by hand. Do not re-apply the optimization outside the normal goal cycle — if the optimization is still wanted, it should be re-proposed as a normal `Goals/` goal and flow through architect/review/test/QA/acceptance.

## Acceptance

- `git log main --oneline` no longer contains 552548e0ac
- `goalq validate` exits 0 on `main`
- `process-commits.sh` reports 0 direct-commit FLAGs for the next window
- `MARKETING_VERSION` advanced correctly on the revert merge (minor bump for app sources)
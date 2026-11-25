---
id: simcore-layout-version-bump
title: simcore-layout-cleanup merge shipped patch bump instead of minor
status: planning
priority: 25
track: infra
depends: []
areas: [ci, versioning]
---

## Why
Commit 73d1cb79ce (simcore-layout-cleanup: merge agent/simcore-layout-cleanup into main) changed app sources (Sources/SimulationCore/Session/*.swift plus project.pbxproj) but the merge shipped MARKETING_VERSION 0.77.3 -> 0.78.1, a patch bump. Per project versioning policy, any merge touching app sources requires at least a minor bump (0.78.0). A follow-up commit beca22975f then bumped 0.78.1 -> 0.78.2 as another patch. The version at merge time does not reflect the change class, which breaks downstream version-dependent checks and release tooling. The FLAG was raised by scripts/process-commits.sh in the commit window c8965c75 -> c91ec85 (33 commits).

## Scope
Fix the merge-goal/version-bump path so that any merge landing app-source changes on main advances MARKETING_VERSION by at least minor (not patch) relative to the pre-merge main version. This is a game-repository tooling fix; the process pass never edits the game repo itself. The next exploration pass adds this goal to Goals/Planning/ and a refinement pass dispatches it as a normal goal pass. Do not edit any game file from this pass.

## Acceptance
- MARKETING_VERSION on main after any app-source merge advances by at least minor relative to the version before the merge.
- scripts/process-commits.sh reports no FLAG for "app sources changed but shipped as a patch bump" for merges in future commit windows.
- The biome-creature-rosters frontmatter mismatch is not part of this goal; it is tracked separately.
- Do not send Telegram messages; the supervisor does that from the status file.
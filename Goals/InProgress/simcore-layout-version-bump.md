---
id: simcore-layout-version-bump
title: simcore-layout-cleanup merge shipped patch bump instead of minor
status: inprogress
priority: 25
track: infra
depends: []
blocked-by: []
areas: [ci, versioning]
---

## Why

Commit 73d1cb79ce (simcore-layout-cleanup merge) changed app sources under
Sources/SimulationCore but the merge shipped MARKETING_VERSION 0.77.3 -> 0.78.1,
a patch bump. Per PLAN.md versioning policy, any merge touching app sources
requires at least a minor bump (patch reset to zero, e.g. 0.78.0). A follow-up
commit beca22975f then bumped 0.78.1 -> 0.78.2 as another patch. The version at
merge time does not reflect the change class, which breaks downstream
version-dependent checks and release tooling. Git history cannot be rewritten,
so this goal is forward-looking only: ensure merge-goal.sh never ships a patch
bump for an app-source merge going forward. The FLAG was raised by
scripts/process-commits.sh in the commit window c8965c75 -> c91ec85.

## Scope

In scope:
- The future implementation pass edits merge-goal.sh in the config repo
  (~/.config/opencode/skills/noirpx-loop-v2/scripts/merge-goal.sh), specifically
  bump_version()'s auto-detection, so any merge landing app-source changes
  (Sources/ or AppleHost/) advances MARKETING_VERSION by at least minor relative
  to pre-merge main.
- Add regression verification that auto mode classifies app-source merges as
  minor (patch reset to zero) and docs/refactor/tests-only merges as patch.
- Keep MARKETING_VERSION consistent across Debug/Release configs (single
  project.pbxproj value).
- Branches must not bump MARKETING_VERSION; the bump is set once at integration
  by merge-goal.sh and folded into the merge commit via --amend.

Out of scope:
- Rewriting git history or existing tags (the wrong 0.78.1 / 0.78.2 bumps stand).
- Any version bump in this refinement pass (this pass only moves the goal file
  Planning -> Todo).
- The biome-creature-rosters frontmatter mismatch (tracked separately).
- Any game source code change.

## Acceptance

- Goal file exists in Goals/Todo/ with status: todo, priority: 25, track: infra,
  depends: [], blocked-by: [], areas: [ci, versioning].
- scripts/process-commits.sh reports no FLAG for "app sources changed but
  shipped as a patch bump" for merges in future commit windows.
- merge-goal.sh auto mode classifies a branch touching Sources/AppleHost as
  minor (patch reset to zero) and a docs-only/refactor-only branch as patch.
- `python3 scripts/goalq.py validate` passes on the branch.

## Result

Written at delivery: a short merge summary and the unverified dimensions.

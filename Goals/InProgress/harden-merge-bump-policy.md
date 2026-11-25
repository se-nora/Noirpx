---
id: harden-merge-bump-policy
title: Harden merge-goal.sh to reject patch bumps on app-source merges
status: inprogress
priority: 14
track: infra
depends: []
blocked-by: []
areas: [repo-hygiene]
---

## Why

process-commits.sh flagged two merges in the current review window (bf63249eb6..f0cc3492f2) that changed app sources but shipped patch bumps: 3ac11f6167 (host-sim-thread-verify: AppleHost/HostView.swift + PLAN.md, MARKETING_VERSION 0.86.5 → 0.87.1, expected minor 0.87.0) and d54fb2a102 (audio-host-engine: AppleHost/AudioEngine.swift et al., 0.87.6 → 0.88.1, expected minor 0.88.0). process-commits.sh detects these correctly every time; the fix side is merge-goal.sh's bump_version() in the skills repo, which lets a patch bump through on app-source merges. Per references/process-improvement.md this is game-repository tooling: handled by a dev-loop request, never a game-repo edit from the process pass.

## Scope

On a feature branch from integration-main, via scripts/merge-goal.sh holding the integration lock:

Modify merge-goal.sh's bump_version() to detect app-source changes (Sources/ or AppleHost/) and reject patch bumps: exit non-zero with a clear error message ("App-source changes require minor or major bump; patch not allowed"). Non-app-source changes (docs, scripts, tests) still allow patch bumps.

Do not correct the version drift from past bad merges (3ac11f6167, d54fb2a102). The current MARKETING_VERSION 0.89.2 reflects actual merged history. Harden the policy going forward; a future clean minor (e.g., 0.90.0) is a normal release decision, not a correction.

Do not change Sources/ or Tests/ code; game sources untouched.

## Acceptance

- merge-goal.sh exits non-zero when `bump_version patch` is requested and staged changes touch `Sources/` or `AppleHost/`
- merge-goal.sh accepts `bump_version minor` (or `major`) for same app-source changes
- Non-app-source changes (docs, scripts, tests) still allow `patch`
- Clear error message names the policy and the offending paths
- Existing unit tests pass; new unit test covers the detection logic
- goalq validate on main exits 0
- The merge lands through merge-goal.sh with the integration lock held, not as a direct commit on main

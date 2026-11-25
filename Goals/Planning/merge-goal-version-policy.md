---
id: merge-goal-version-policy
title: Enforce minor MARKETING_VERSION bump on app-source merges in merge-goal.sh
status: planning
priority: 14
track: infra
depends: []
blocked_by: []
areas: [repo-hygiene]
---

## Why

process-commits.sh flagged two merges in the current review window (bf63249eb6..f0cc3492f2) that changed app sources but shipped patch bumps: 3ac11f6167 (host-sim-thread-verify: AppleHost/HostView.swift + PLAN.md, MARKETING_VERSION 0.86.5 -> 0.87.1, expected minor 0.87.0) and d54fb2a102 (audio-host-engine: AppleHost/AudioEngine.swift et al., 0.87.6 -> 0.88.1, expected minor 0.88.0). The same class recurred earlier (73d1cb79ce simcore-layout-cleanup, 3d638fc155 material-initial-values; handled once by the delivered simcore-layout-version-bump goal 0.83.2, which fixed the symptom but not the cause). process-commits.sh (loop machinery) detects these correctly every time; the fix side is merge-goal.sh's bump_version() in the game repo, which lets a patch bump through on app-source merges. Per references/process-improvement.md this is game-repository tooling: handled by a dev-loop request, never a game-repo edit from the process pass.

## Scope

On a feature branch from integration-main, via scripts/merge-goal.sh holding the integration lock:
1. Harden merge-goal.sh bump_version() so any merge touching Sources/ or AppleHost/ forces a minor bump (MARKETING_VERSION X.Y.0) and rejects shipping a patch bump on app-source merges.
2. Correct the version drift from 3ac11f6167 and d54fb2a102 through a merge-goal.sh-mediated commit on main (do not rewrite history; project.pbxproj MARKETING_VERSION only).
Do not change Sources/ or Tests/ code; game sources untouched.

## Acceptance

- process-commits.sh on the current main window raises no "app sources changed but the merge shipped ... (patch bump, expected a minor bump)" FLAG.
- goalq validate on main exits 0.
- The correction merge lands through merge-goal.sh with the integration lock held, not as a direct commit on main.
- Do not send Telegram messages; the supervisor does that from the status file.
- A failing test is answered with a change or a new diagnosis, never another identical run. If the same test fails twice with no source edit in between, edit the code (or the test, when its expectation is wrong) and say what hypothesis the change tests. Three unproductive runs of the same slow test is the cap: deliver on the green fast tier with the failure written into `## Result` as an unverified dimension, or write BLOCKED with the failing assertion and what you tried. Never push, publish, force-push, reset, or delete worktrees/branches. The supervisor removes merged feature worktrees after the pass ends.
- Treat every entry in the feedback log as direction from the project owner (Nora); the newest entry wins.

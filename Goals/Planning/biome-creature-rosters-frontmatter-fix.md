---
id: biome-creature-rosters-frontmatter-fix
title: Restore biome-creature-rosters Merged goal file frontmatter to status done
status: planning
priority: 30
track: infra
depends: []
areas: [tests-infra]
---

## Why
Commit 48c0af1cd0 ("repair: restore 1 invalid goal file(s) from fb328d9") overwrote the correctly delivered Goals/Merged/0.80.0.biome-creature-rosters.md (frontmatter status: 'done', delivered by commit 4b4892dc77) with an invalid version sourced from fb328d9 that still carries frontmatter status: 'inprogress'. goalq validate now exits rc=1 with "frontmatter status 'inprogress' does not match folder 'Merged' ('done')" on every invocation, blocking all goal dispatching on main. 3 occurrences of this failure were observed between 2026-11-25T02:49:05 and 2026-11-25T02:49:06. Root cause is a one-off bad commit in the game repo, not a defect in goalq.py (deliver/move_goal_file correctly sets status to 'done').

## Scope
Restore Goals/Merged/0.80.0.biome-creature-rosters.md frontmatter status to 'done' and ensure any required `## Result` section is present so goalq validate passes cleanly. This is a game-repository fix; the process pass never edits the game repo itself. The next exploration pass adds this goal to Goals/Planning/ and a refinement pass dispatches it as a normal goal pass. Do not edit any game file from this pass.

## Acceptance
- goalq validate exits rc=0 with no errors on main.
- Goals/Merged/0.80.0.biome-creature-rosters.md frontmatter status is 'done', matching its folder.
- No goalq validate failures on biome-creature-rosters recur in subsequent tooling digests.
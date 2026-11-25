---
id: biome-creature-rosters-frontmatter-fix
title: Restore biome-creature-rosters Merged goal file with correct done status
status: inprogress
priority: 30
track: infra
depends: []
areas: [tests-infra]
---

## Why
Commit 48c0af1cd0 ("repair: restore 1 invalid goal file(s) from fb328d9") deleted the correctly delivered Goals/Merged/0.80.0.biome-creature-rosters.md entirely because fb328d9 did not contain it. The goal history is now incomplete — every delivered goal should have a Merged record. This restores traceability and keeps goalq validate clean.

## Scope
Create Goals/Merged/0.80.0.biome-creature-rosters.md from the original delivered content at commit 4b4892dc77:
- Copy full frontmatter and body (## Result, ## Verification sections)
- Change frontmatter `status: inprogress` → `status: done` (matches Merged folder)
- Keep all other frontmatter fields as delivered (id, title, priority, track, depends, areas)
- No game source changes — purely goal-file metadata restoration

## Acceptance
- [ ] Goals/Merged/0.80.0.biome-creature-rosters.md exists at HEAD with frontmatter `status: done`
- [ ] File contains the original `## Result` and `## Verification` sections from 4b4892dc77
- [ ] `goalq validate` exits rc=0 with no errors on main
- [ ] Merged goal count is 79 (was 78 before restore)

## Non-Goals
- Do not modify any game code, assets, simulation, rendering, or platform code
- Do not change goalq.py or tooling scripts
- Do not alter any other goal files

## Result
Delivery recording only: the goal's intent (restore Goals/Merged/0.80.0.biome-creature-rosters.md with `status: done`) was already satisfied on main by commit 3cdc4b9 (merged count 78→79, file matches original 4b4892dc77 with Result/Verification sections, goalq validate rc=0). No game source changes; feature branch agent/biome-creature-rosters-frontmatter-fix is 0 commits ahead of main and clean. Unverified dimensions: none.
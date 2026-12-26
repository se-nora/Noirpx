---
id: cave-run-creature-habitat-gaps
title: Give Cave Run's never-placed creature rows somewhere to spawn
status: planning
priority: 47
complexity: 5
track: noita
depends: [creature-roster-breadth]
blocked-by: []
areas: [entities, worldgen]
runner: claude
---

## Why
slimeskimmer places nothing in Cave Run (levels 1, 4, 6) and crystalstalker places nothing on levels 5 and 8, so those roster rows never reach the player.

## Scope
Per gap, give the species a valid site (spawn rule or terrain) or remove the row. No new species. Non-goal: the streamed world (`streamed-creature-habitat-gaps`).

## Acceptance
- Every Cave Run roster row places its species on at least one sampled seed, shown by a test.
- Each biome still spawns at least four species and no two share a set.
- Changed pinned values are listed and same-seed replays match.

---
id: creature-boss-encounters
title: A multi-phase boss with an arena and health bar
status: inprogress
priority: 45
complexity: 9
runner: claude
track: noita
depends: [creature-species-framework, creature-attack-archetypes, creature-pathfinding-unblock, biome-descent]
blocked-by: []
areas: [entities, worldgen, hud]
---

## Why
Noita's bosses anchor a layer: a unique arena, telegraphed phases, adds, and a visible health bar. Noirpx levels end at a shaft goal with no antagonist.

## Scope
Add one original multi-phase boss for a deep biome: a sealed arena generated in that biome, phase transitions at health thresholds, several telegraphed attacks, summoned adds, a boss health bar in the HUD, and a defeat reward that opens the descent. Boss state is session state and must replay deterministically.

## Acceptance
- The boss changes behavior at least twice at health thresholds, with distinct telegraphed attacks per phase. - The HUD shows a boss bar with current/max health only while the boss is engaged. - Defeating the boss opens the descent and drops a reward; dying resets the encounter on a new run. - The arena is sealed, contains no random spawns, and is reachable from the level. - Deterministic replay and a capture of the arena with the boss bar pass.

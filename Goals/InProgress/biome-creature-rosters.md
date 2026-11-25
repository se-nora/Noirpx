---
id: biome-creature-rosters
title: Per-biome enemies and hazards
status: inprogress
priority: 28
track: noita
depends: [creatures, biome-roster-expansion]
blocked-by: []
areas: [entities]
---

## Why
In Noita a biome is defined as much by what hunts you there as by its materials. Cave Run spawns 3-5 `crawler` creatures in one corridor beside the spawn shaft regardless of biome, so depth changes the palette but not the threat.

## Scope
Add at least three original creature kinds and a per-biome spawn table (kind, count budget, depth scaling, spawn rules). Add biome hazards such as falling ice, spore clouds, ember vents, or rising water, expressed through the existing material and creature systems where possible. Spawns stay seeded, capped, and connected to valid floor cells.

## Acceptance
- Every biome in `biome-roster-expansion` has a documented creature roster and at least one biome where a new creature kind appears. - Spawn counts respect the per-biome budget and never exceed the entity cap. - Deterministic spawns per seed; existing creature tests pass. - Screenshots of at least two new creatures in their biomes. - MARKETING_VERSION minor bump.

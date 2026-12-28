---
id: level-biome-terrain-tiers
title: Put the terrain tiers into the run levels
status: todo
priority: 46
complexity: 6
runner: claude
track: noita
depends: [material-terrain-tiers, digging-bolt-terrain-tiers]
blocked-by: []
areas: [worldgen, sim-rules]
---

## Why
No level biome lists a terrain tier, so a player never meets them in a run.

## Scope
Add fitting tiers to the existing `CaveBiomeRoster` biomes, and place bone in at least one. No new biomes or materials. State whether the streamed world places them too. Glass keeps its current blast behaviour.

## Acceptance
- A test finds each of the nine tiers and bone in at least one level biome on sampled seeds.
- Every level stays connected and replays identically, and changed pinned values are listed.
- App captures of at least three levels show tiers in a real run.

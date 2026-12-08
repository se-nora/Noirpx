---
id: world-streaming-biome-content
title: Biome content for the streamed world
status: planning
priority: 42
complexity: 6
track: noita
depends: [world-streaming, world-biome-registry]
blocked-by: []
areas: [worldgen]
runner: claude
---

## Why
The streamed world's generator has four fixed depth bands (rock with sand,
water and sand, ice and water, lava pockets), enough to measure streaming but
not to feel like distinct places. Biomes should come from the biome registry.

## Scope
Replace the fixed bands of `StreamedWorldGenerator` with registry biomes,
still a pure, integer-only, position-keyed function of seed and cell with no
seams at generation-chunk edges, keeping the guide corridor and galleries
navigable.

## Acceptance
- Per-biome seam, determinism and navigability tests like the existing
  generator tests.
- A per-biome acting-cell budget test against
  `StreamedWorld.maxActingCellsInSimulatedRegion`, and `SimBenchmark --streaming`
  still within its tick budget.
- Screenshots of each biome from the live streamed snapshot.

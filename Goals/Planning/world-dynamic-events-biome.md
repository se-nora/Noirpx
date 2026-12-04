---
id: world-dynamic-events-biome
title: Biome-affinity tuning + tall-world persistence + viewport proximity
status: planning
priority: 52
track: noita
depends: [world-dynamic-events-scheduler, world-dynamic-events-hud, world-continuous-descent]
blocked-by: []
areas: [sim-rules, worldgen, hud]
group: world-dynamic-events
---

## Why

Per-biome event tuning (frequency, intensity, allowed kinds), event persistence across biome bands in a single tall world, and player-proximity targeting using the viewport (so "things happen when the player is there" per 2026-11-25 feedback). Requires `world-continuous-descent` for tall world and biome bands.

## Scope

- Biome event registry: `BiomeEventConfig` per biome (event weights, min/max interval, intensity range, allowed kinds)
- `WorldEventScheduler.generatePlan` reads biome config for each level/band
- Tall world: single plan for entire run (not per-level), events can fire in any active band
- Viewport proximity: `CaveRun.advance` passes `activeChunks` (viewport-bounded) to scheduler; events preferentially target regions within/near active chunks
- HUD banner already exists from `world-dynamic-events-hud`

## Acceptance

- Different biomes produce visibly different event mixes in fixtures
- Tall world run (2+ levels) has events in both levels, plan persists across `nextLevel`
- Events cluster near viewport in manual play test
- Default tier green

## Result
---
id: world-dynamic-events-biome
title: Biome-affinity tuning + tall-world persistence + viewport proximity
status: todo
priority: 52
complexity: 2
track: noita
depends: [world-dynamic-events-biome-registry, world-dynamic-events-viewport-targeting, world-dynamic-events-biome-tall-persistence]
blocked-by: []
areas: [sim-rules, worldgen, hud]
group: world-dynamic-events
runner: claude
---

## Why

Parent umbrella goal for biome-specific event tuning, cross-band event persistence in a tall world, and player-proximity targeting using the viewport (so "things happen when the player is there" per 2026-11-25 feedback). Three independent delivery slices:

1. `world-dynamic-events-biome-registry`: Per-biome `BiomeEventConfig` registry (event weights, min/max interval, intensity range, allowed kinds) read by `WorldEventScheduler.generatePlan`. Works against current single-level `CaveRun` — no tall world needed.
2. `world-dynamic-events-viewport-targeting`: Viewport-proximity region resolution at fire time. `CaveRun.advance` already passes `activeChunks`; events target regions within/near active chunks. Works today without tall world.
3. `world-dynamic-events-biome-tall-persistence`: Single event plan for the entire tall world run, persisting across biome bands. Requires `world-continuous-descent`.

HUD banner already delivered by `world-dynamic-events-hud`.

## Scope

This is an umbrella goal. Sub-goals deliver the implementation:

- `world-dynamic-events-biome-registry`: `Sources/SimulationCore/Session/WorldEventBiomeRegistry.swift` (new) + `WorldEventScheduler.generatePlan` integration.
- `world-dynamic-events-viewport-targeting`: `WorldEventPlanEntry` gains `TargetingMode`; `advanceWorldEvents` takes `activeChunks` and resolves proximity; `ChunkRegion.expanded(by:)` helper.
- `world-dynamic-events-biome-tall-persistence`: `CaveRun` generates plan once for full tall world; no per-`nextLevel()` regeneration; plan entries carry target biome level.

## Acceptance

All three sub-goals merged and passing their acceptance criteria. The game has:

- Different biomes produce visibly different event mixes in fixtures
- Tall world run (2+ biome bands) has events in both levels, plan persists across `nextLevel`
- Events cluster near viewport in manual play test
- Default tier green

## Non-Goals

- New event kinds (handled by their own slices).
- Save/persist event plan.
- Viewport-based scheduling (changing trigger/kind based on player position) — only targeting is proximity-based.

## Result
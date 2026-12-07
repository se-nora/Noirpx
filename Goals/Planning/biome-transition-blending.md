---
id: biome-transition-blending
title: Blended biome transitions with mixed materials, hazards, and ambient
status: planning
priority: 24
track: noita
depends: [world-biome-registry, world-continuous-descent]
blocked-by: []
areas: [worldgen, streaming]
---

## Why

PLAN.md pillar 4 (descent and run structure) and the `world-biome-variety` goal (p40, waiting) mention "blended biome transitions" as missing. Currently `CaveBiomeConfig` defines discrete bands with hard boundaries. Noita-like descent requires smooth transitions where materials, creatures, hazards, and ambient light/color blend over 100–200 cells between biomes, creating natural gradients rather than hard lines.

## Scope

**World generation (SimulationCore/World):**
- `BiomeTransition.blend(upper: CaveBiomeBand, lower: CaveBiomeBand, blendHeight: Int) -> BlendedBand` — produces a transition band config
  - Material palette: weighted blend of upper/lower densities (e.g., upper coal 80% → 20% over blend height)
  - Creature roster: mixed spawn tables, upper creatures fade out, lower fade in
  - Hazards: both biomes' hazards active at reduced frequency in transition
  - Ambient light/color: interpolated from `world-biome-registry` ambient values
- `CaveWorldGenerator` inserts blended bands between each biome band when `world-continuous-descent` is active
- Blend height: 128 cells (configurable, scales with world height)

**Streaming integration (StreamedWorld):**
- `StreamedWorldGenerator` supports blended bands for the streamed run
- Priority-driven residency respects transition zones (no special handling needed)

**Tests:**
- Unit test: blended band material densities interpolate correctly at top/middle/bottom
- Unit test: creature spawn weights shift smoothly across transition
- Sandbox scenario `BiomeTransition` — descent through a transition zone, verifies mixed materials and creatures

## Acceptance

- Transition between any two biomes produces a 128-cell blended band
- Material densities at transition midpoint are ~50/50 blend of adjacent biomes
- Creature spawns in transition include kinds from both biomes at reduced rates
- Ambient light/color interpolates smoothly (verified via `world-biome-registry` values)
- No hard visual boundary visible in rendered descent
- Sandbox scenario renders to MP4 showing smooth transition
- `swift test --parallel -c release` passes

## Result

Written at delivery.
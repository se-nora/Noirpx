---
id: world-biome-registry
title: Unified biome registry with ambient and motifs
status: inprogress
priority: 41
complexity: 4
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [world]
runner: claude, opencode
group: world-biome-variety
---

## Why

Biome data (densities, carve params, creature rosters) is scattered across `CaveBiomeRoster`, `CaveBiomeConfig`, and `CaveBiomeBand`. There is no single registry keyed by biome that holds ambient light/color, preferred hazards, preferred structures, and material palette. Audio already reads biome for crossfade, but no canonical ambient value exists per biome. A registry makes biome data queryable by host and UI, and lets `world-continuous-descent` stitch biomes with consistent ambient across the continuous world.

## Scope

Add `BiomeRegistry` keyed by biome id/name:

- Per-biome entry: ambient color, ambient light level, hazard types, structure motif types, material palette, display name
- Populated from `CaveBiomeRoster` 8 specs at init (deterministic, no RNG)
- O(1) lookup: `BiomeRegistry.entry(for:)` by biome name and by `CaveBiomeBand`
- Wire ambient into `CaveBiomeConfig`/band data so it travels with generation
- Blend zones between bands already exist (`transitionRows`); registry ambient feeds band ambient consistently
- Data-driven via biome config; adding a biome config auto-registers its entry
- Same seed + height → identical registry entries (pure function of level+height)

Out of scope: audio crossfade implementation (belongs to audio goals), material behavior reactions (belongs to `biome-material-behaviors`), continuous-descent stitching logic (belongs to `world-continuous-descent`).

## Acceptance

- [ ] `BiomeRegistry.entry(for:)` returns ambient color/light, hazards, structures, palette per biome
- [ ] All 8 roster biomes registered; lookup is O(1) and deterministic
- [ ] Ambient differs per biome (e.g., Crystal Lab bright/magic vs Frozen Vault dim/cold)
- [ ] Same seed + height → bit-identical registry entries
- [ ] `swift test --parallel -c release` passes; registry tests added
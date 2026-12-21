---
id: world-biome-transitions
title: Blended biome transitions at band boundaries
status: inprogress
priority: 44
complexity: 6
track: noita
depends: [world-biome-registry]
blocked-by: []
areas: [worldgen]
runner: claude
group: world-biome-variety
---

## Why

Current `transitionRows` (1 or 2) only interpolates carve threshold/frequency and density multipliers. Structural motifs and hazards should also blend across band boundaries so biome changes feel gradual, not abrupt. Noita's biome boundaries show gradual structural and hazard shifts over several screens.

## Scope

Extend `CaveWorldGenerator` interpolation logic for transition rows:

- Structure passes: blend motif probabilities in transition rows (e.g., 50% pillarField + 50% bridgeSpan from adjacent biomes)
- Hazard passes: allow both biomes' hazards at reduced density in transition rows
- Add transition-specific motifs: `iceToStonePillar`, `lavaToWaterFall`, `fungalToStoneWall` (data-driven via registry)
- Transition logic uses existing `transitionRows` (1 or 2) from `CaveBiomeConfig`
- Blend band of 128 cells (configurable); reconcile it with `transitionRows`, reshaping the interpolation if rows cannot express it
- Material densities interpolate across the band (about 50/50 at the middle)
- Creature spawn tables mix: upper creatures fade out, lower ones fade in
- Hazards of both biomes run at reduced rate inside the band
- Ambient light and color interpolate between the two biomes' registry values

Out of scope: audio crossfade (audio goals), material reaction blending (belongs to `biome-material-behaviors`), continuous-descent stitching (belongs to `world-continuous-descent`).

## Acceptance

- [ ] Visual inspection: band boundaries show gradual structural/hazard change over the blend band
- [ ] No hard cutoff: pillars don't stop exactly at band edge; gas pockets thin out
- [ ] Transition-specific motifs appear only in transition rows
- [ ] Deterministic: same seed = identical transition cells
- [ ] Regression test: transition row material/structure counts match golden masters
- [ ] `swift test --parallel -c release` passes; transition blend tests added
- [ ] Unit tests: material densities at the top, middle and bottom of the band, and creature spawn weights across it
- [ ] A `BiomeTransition` showcase scenario descends through a band and shows mixed materials, creatures and light

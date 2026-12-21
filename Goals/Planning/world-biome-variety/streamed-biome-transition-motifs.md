---
id: streamed-biome-transition-motifs
title: Transition motifs inside streamed blend zones
status: planning
priority: 47
complexity: 7
track: noita
depends: [world-biome-structure-templates-streamed, world-biome-transitions]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
group: world-biome-variety
---

## Why

Streamed blend zones mix only pocket materials and creature rosters; no shape
marks a transition. A motif that spans the two biomes would make the change
readable at a glance.

## Scope

- [ ] Place transition motifs only inside streamed blend zones, using the
  streamed placement rules from `world-biome-structure-templates-streamed`, so
  the result is a pure function of the seed and independent of chunk load order.
- Out of scope: Cave Run transition motifs (`cave-run-biome-blend-structures`),
  ambient light (`streamed-biome-ambient-light`).

## Acceptance

- [ ] Over seeds 42 and 1-8, motifs appear only inside blend zones.
- [ ] Loading chunks in two different orders gives identical cells; save then
  reload keeps the motifs.
- [ ] Digest versions are bumped, fingerprints and goldens re-recorded and docs
  and PLAN.md updated if generation output moves.
- [ ] A showcase MP4 reaches a motif.
- [ ] `swift test --parallel -c release` passes; tests added.

## Result

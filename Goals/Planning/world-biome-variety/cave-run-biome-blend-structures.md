---
id: cave-run-biome-blend-structures
title: Blend structures and hazards across Cave Run band transitions
status: planning
priority: 45
complexity: 6
track: noita
depends: [world-biome-transitions]
blocked-by: []
areas: [worldgen]
runner: claude
group: world-biome-variety
---

## Why

Cave Run's `transitionRows` (1 or 2 rows) blends only the carve threshold and
the material densities, so pillars and gas stop at the band edge. Biome changes
in Cave Run read as abrupt next to the streamed world's blend zones.

## Scope

- [ ] Blend structure motif odds and both bands' hazards (at a reduced rate)
  across the Cave Run transition rows, with the band height reconciled to
  `transitionRows` (reshape the interpolation if rows cannot express it).
- [ ] Add registry-driven Cave Run transition motifs `iceToStonePillar`,
  `lavaToWaterFall` and `fungalToStoneWall`, placed only in transition rows.
- [ ] Reword the stale "band seam" comment at
  `Tests/SimulationCoreTests/StreamedWorldBlendTests.swift:346`.
- Out of scope: streamed-world blending (delivered by `world-biome-transitions`),
  streamed transition motifs (`streamed-biome-transition-motifs`), ambient
  light (`streamed-biome-ambient-light`).

## Acceptance

- [ ] Tests count motifs and hazards at the top, middle and bottom of a band
  transition and show a monotonic shift from one biome's mix to the other's.
- [ ] Transition motifs appear only in transition rows.
- [ ] The same seed gives identical output; digests and fingerprints are
  re-recorded where generation output moves.
- [ ] A showcase MP4 shows a pillar or gas thinning across a boundary.
- [ ] `swift test --parallel -c release` passes; tests added.

## Result

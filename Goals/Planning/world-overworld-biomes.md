---
id: world-overworld-biomes
title: Give the overworld several biomes as playing fields
status: planning
priority: 48
track: noita
depends: [world-surface-opening]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why

Owner direction: the overworld exists and, in the end state, provides
different playing fields and biomes, as in Noita (PLAN.md, "The overworld").
`world-surface-opening` delivers one uniform surface.

## Scope

- Split the surface horizontally into regions that play differently: terrain
  shape, materials, hazards and creatures, each placed as a pure function of
  seed and cell.
- The refinement pass chooses the first regions, how far they reach below the
  surface, the transitions between them, and splits this into sub-goals.
  Surface creatures and structures belong to those sub-goals.
- Decide whether the sky and daylight differ per region, together with
  `surface-daylight` and `world-sky-parallax-stack`.
- Original biomes and names only.

## Acceptance

- To be written by refinement. At least: walking the surface from the start
  crosses visibly and mechanically different regions.

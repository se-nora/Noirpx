---
id: world-map-discovery
title: Explored-world map for large caves
status: inprogress
priority: 32
track: noita
depends: [world-scale-baseline]
blocked-by: []
areas: [hud, renderer]
---

## Why
Noita's map is what keeps a 35,840-cell-wide world navigable. A 256-cell world needs no map; once the world is several screens across the player loses orientation and cannot tell which branches, sanctuaries, and biomes they have already seen.

## Scope
Add a toggleable map overlay derived only from published simulation state: downsample visited cells, reveal as the player explores (fog of war), and mark biome bands, sanctuaries, and discovered points of interest. The renderer reads snapshots and never mutates the world. Persist nothing beyond the run unless saves already own it.

## Acceptance
- Toggling the map shows explored regions growing as the player moves and unexplored regions hidden. - Biome bands, sanctuaries, and discovered reward rooms are marked. - The overlay is derived from the snapshot: no simulation mutation and no digest change from opening the map. - Tests for reveal accumulation and POI marking; screenshot of the overlay. - MARKETING_VERSION minor bump.

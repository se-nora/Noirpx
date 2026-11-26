---
id: world-biome-variety
title: World biome variety and structure
status: planning
priority: 40
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [world, generation]
group: ""
---

## Why

`CaveWorldGenerator` produces a single cave biome layout with bands and pockets. PLAN.md pillar 1 lists "biome variety, structure" as gaps. Noita-like play requires distinct biomes (coal pits, snowy depths, fungal caverns, hiisi base, lab, temple) each with unique materials, creatures, hazards, and structural motifs (tunnels, rooms, pillars, bridges, traps). The generator needs biome transitions, structural templates, and hazard placement.

## Scope

- Biome registry: name, material palette, creature palette, hazard types, structural motifs, ambient light/color
- Biome bands: vertical sequence with smooth transitions (blend zones between bands)
- Structural templates: rooms (spawn, shop, boss, secret), tunnels (straight, curved, branching), pillars, bridges, traps
- Hazard placement: falling ice, gas pockets, explosive barrels, lava flows, acid pools, thorn vines
- Biome-specific material behaviors: freezing water in snowy, gas ignition in coal, fungal growth in fungal
- World stitching: continuous descent with biome transitions at band boundaries
- Deterministic: same seed = identical biome layout, structures, hazards

Out of scope: specific creature rosters (creature-spawn-ecology), specific material rosters (material-roster-breadth), biome music/ambience.

## Acceptance

- Generator produces 6+ distinct biomes in vertical sequence with blend zones
- Each biome has unique material palette, hazards, and structural motifs
- Structural templates stamp correctly without overlapping spawn/goal
- Hazard placement is biome-appropriate and deterministic
- Continuous descent works across biome boundaries
- Same seed = bit-identical world
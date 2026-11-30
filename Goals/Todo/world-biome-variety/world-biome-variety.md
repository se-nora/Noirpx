---
id: world-biome-variety
title: World biome variety and structure
status: todo
priority: 40
track: noita
depends: [world-continuous-descent, world-biome-hazards, world-biome-structure-templates, world-biome-registry]
blocked-by: []
areas: [world, generation]
group: world-biome-variety
---

## Why

`CaveWorldGenerator` produces a single cave biome layout with bands and pockets. PLAN.md pillar 1 lists "biome variety, structure" as gaps. Noita-like play requires distinct biomes (coal pits, snowy depths, fungal caverns, hiisi base, lab, temple) each with unique materials, creatures, hazards, and structural motifs (tunnels, rooms, pillars, bridges, traps). The generator needs biome transitions, structural templates, and hazard placement.

Existing code provides 8 biome bands with material palettes, creature rosters, chamber/shaft placement, and branch/pocket generation. What's missing: biome-specific hazards beyond falling ice, structural templates beyond chambers/shafts/branches, and a unified registry tying ambient light/color/hazards/structures to biomes.

This parent goal aggregates three independently deliverable sub-goals:
- **world-biome-hazards** — biome-specific hazard placement (gas, explosives, vines, lava, acid)
- **world-biome-structure-templates** — themed structural motifs (boss rooms, secret rooms, pillars, bridges, traps)
- **world-biome-registry** — unified biome registry for ambient, hazards, structures, materials

Each sub-goal ships observable world-generation behavior and deterministic replay verification.

## Scope

Orchestrate the three sub-goals in dependency order (all depend on `world-continuous-descent`). No additional code changes in this parent goal; delivery is the merge of the sub-goals.

Out of scope: creature rosters (handled by existing `CaveBiomeRoster`), material rosters (separate `biome-material-behaviors`), biome music/ambience (audio), continuous descent plumbing (handled by `world-continuous-descent` and its deps).

## Acceptance

- [ ] `world-biome-hazards` merged (biome-appropriate hazards placed deterministically)
- [ ] `world-biome-structure-templates` merged (each biome stamps ≥1 unique structural motif)
- [ ] `world-biome-registry` merged (each biome has distinct ambient light/color; registry lookup O(1))
- [ ] Deterministic replay verified: same seed = identical hazards, structures, ambient per biome
- [ ] `swift test --parallel -c release` passes on each integration
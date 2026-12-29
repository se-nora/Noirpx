---
id: world-biome-variety
runner: claude
title: World biome variety and structure
status: todo
priority: 40
complexity: 2
track: noita
depends: [world-continuous-descent, world-biome-registry, world-biome-structure-templates, world-biome-hazards, world-biome-transitions, world-biome-structure-templates-streamed, world-biome-structure-templates-open-access, world-biome-structure-templates-second-motif, streamed-biome-transition-motifs, streamed-biome-ambient-light]
blocked-by: []
areas: [worldgen, streaming]
group: world-biome-variety
---

## Why

`CaveWorldGenerator` produces a single cave biome layout with bands and pockets. PLAN.md pillar 1 lists "biome variety, structure" as gaps. Noita-like play requires distinct biomes (coal pits, snowy depths, fungal caverns, hiisi base, lab, temple) each with unique materials, creatures, hazards, and structural motifs (tunnels, rooms, pillars, bridges, traps). The generator needs biome transitions, structural templates, and hazard placement.

Existing code provides 8 biome bands with material palettes, creature rosters, chamber/shaft placement, and branch/pocket generation. What's missing: biome-specific hazards beyond falling ice, structural templates beyond chambers/shafts/branches, a unified registry tying ambient light/color/hazards/structures to biomes, and blended biome transitions.

This parent goal aggregates these sub-goals:
- **world-biome-registry** — unified biome registry for ambient light/color, hazards, structures, materials
- **world-biome-structure-templates** — themed structural motifs (pillars, bridges, special rooms)
- **world-biome-hazards** — biome-specific hazard placement (gas, explosives, vines, lava, acid)
- **world-biome-transitions** — pockets and creatures blend at band boundaries of the streamed world
- **world-biome-structure-templates-streamed** — the sealed structures in the streamed world
- **world-biome-structure-templates-open-access** — one walkable room layout per biome
- **world-biome-structure-templates-second-motif** — a second walkable layout per biome
- **streamed-biome-transition-motifs** — two-biome pillars at the boundaries
- **streamed-biome-ambient-light** — each biome's light in the streamed world

Each sub-goal ships observable world-generation behavior and deterministic replay verification. Most share the area `worldgen`, so they run one after another.

## Scope

Orchestrate the sub-goals in dependency order. No additional code changes in this parent goal; delivery is the merge of the sub-goals.

Out of scope: creature rosters (handled by existing `CaveBiomeRoster`), material rosters (separate `biome-material-behaviors`), biome music/ambience (audio), continuous descent plumbing (handled by `world-continuous-descent` and its deps).

## Acceptance

- [ ] `world-biome-registry` merged (per-biome ambient light/color, hazard set, structure motif set, material palette)
- [ ] `world-biome-structure-templates` merged (each biome stamps ≥1 unique structural motif per run)
- [ ] `world-biome-hazards` merged (biome-appropriate hazards placed deterministically, safety radius ≥ 6 from spawn/goal)
- [ ] `world-biome-transitions` merged (pockets and creatures blend across the boundaries of the streamed world)
- [ ] The four structure goals and `streamed-biome-ambient-light` merged
- [ ] Deterministic replay verified: same seed = identical hazards, structures, ambient per biome
- [ ] `swift test --parallel -c release` passes on each integration
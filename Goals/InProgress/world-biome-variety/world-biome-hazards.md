---
id: world-biome-hazards
title: Biome-specific hazard placement
status: inprogress
priority: 43
complexity: 6
track: noita
depends: [world-biome-registry]
blocked-by: []
areas: [sim-rules]
runner: claude
group: world-biome-variety
---

## Why

Biomes already differ in material densities and creature rosters, but hazard placement is almost nonexistent — only falling ice exists (Frozen Vault via `BiomeHazard`). Noita-like play requires biome-appropriate hazards: gas pockets and explosive barrels in coal/mines, thorn vines in fungal caverns, lava flows in ember shafts, acid pools in flooded galleries. Without them, every biome feels mechanically identical beyond cosmetics.

## Scope

Add a `BiomeHazardPlacement` pass to `CaveWorldGenerator`, running after chambers/shafts/branches/hazards/structures and before the material pocket/vein passes:

- Hazard types: gas pocket, explosive barrel, thorn vine, lava flow, acid pool
- Per-biome hazard set chosen from `CaveBiomeConfig` via `BiomeRegistry` (biome config carries 1-2 preferred hazard types per band)
- Deterministic, seeded placement using the existing seeded-RNG pattern (salts distinct from chamber/shaft/branch salts)
- Clearance radius ≥ 6 cells from spawn/goal (matches existing pad/shaft safety)
- Hazard cells protected from subsequent material placement (sand, pools, pockets, veins) and from `repairConnectivity`/`sealHazards` carving
- No overlap with chambers, shafts, branches, sealed pockets, or structures
- Same seed + size + config → identical hazard layout (bit-identical digest)

Out of scope: hazard runtime behavior/tick logic (damage, spreading, ignition) — belongs to `biome-material-behaviors` and `BiomeHazard` tick integration.

## Acceptance

- [ ] Gas pockets appear in Coal Works deep/mid bands; never within Chebyshev distance 6 of spawn/goal
- [ ] Explosive barrels appear in Collapsed Mine; deterministic per seed
- [ ] Thorn vines appear in Fungal Hollow; lava flows appear in Ember Shafts
- [ ] Same seed + size + config → bit-identical hazard placement across runs
- [ ] Hazards do not overlap chambers, shafts, branches, sealed pockets, or structures
- [ ] New digest version bumped; digest stable for fixed seed/size/config
- [ ] `swift test --parallel -c release` passes; hazard determinism tests added
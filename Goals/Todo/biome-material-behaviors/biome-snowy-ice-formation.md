---
id: biome-snowy-ice-formation
title: Water freezes to ice in snowy depths, melts near lava
status: todo
priority: 44
complexity: 7
epic: materials
depends: [biome-material-behavior-registry, material-thermal-model]
blocked-by: []
areas: [sim-rules, world]
runner: claude
group: biome-material-behaviors
---

## Why

Frozen Vault (level 5) is visually icy but water behaves the same as in other biomes. Water should freeze to ice below a depth threshold and melt near lava, making the snowy biome mechanically distinct. Serves PLAN.md pillar 1 (Living material world).

## Scope

Add per-biome thermal reaction for water in snowy bands:

- `BiomeMaterialBehavior.freezeThreshold` (optional) — temperature below which water → ice
- `BiomeMaterialBehavior.meltThreshold` (optional) — temperature above which ice → water
- In `Simulation.resolve(for: .water)` within a Frozen Vault band: if thermal state heat < freezeThreshold, write `.ice` at source cell
- In `Simulation.resolve(for: .ice)` within a Frozen Vault band: if adjacent lava/fire raises heat > meltThreshold, write `.water`
- Thresholds come from `BiomeMaterialBehaviorRegistry` entry for the cell's band; default (nil) = no biome-specific freeze/melt
- Same seed = identical freeze/melt pattern; transitions at band boundaries blend over `transitionRows` (1-2 world rows), not a full chunk

Out of scope:
- New `Material` cases — uses existing `water` and `ice`
- Freeze/melt in non-snowy biomes — override nil = no behavior
- Ambient temperature field itself — belongs to material-thermal-model

## Acceptance

- [ ] Water cell in Frozen Vault band below freezeThreshold → ice within N ticks (test with seeded run)
- [ ] Ice cell adjacent to lava/fire above meltThreshold → water (test with seeded run)
- [ ] Same seed = identical freeze/melt cells across runs (deterministic replay test)
- [ ] No freeze/melt in biomes where override is nil (Coal Works, Ember Shafts, etc.)
- [ ] Band boundary: cells within `transitionRows` (1-2 world rows) of boundary use blended override
- [ ] `swift test --parallel -c release` passes; no new test over 3 s
- [ ] Digest/rules version bump: water→ice phase change writes new cell material, so this goal changes sim digest; document in interface contract

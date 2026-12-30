---
id: biome-coal-gas-ignition
title: Flammable gas pockets ignite in Coal Works bands
status: todo
priority: 45
complexity: 7
epic: materials
depends: [biome-material-behavior-registry, material-gas-roster]
blocked-by: []
areas: [sim-rules, world]
runner: claude
group: biome-material-behaviors
---

## Why

Coal Works (level 3) has pitch and oil pockets but no gas explosion hazard. Flammable gas pockets that ignite from fire or sparks make the coal biome mechanically dangerous and distinct. Serves PLAN.md pillar 1 (Living material world).

## Scope

Add biome-specific gas ignition behavior for Coal Works:

- `BiomeMaterialBehavior.ignitionThreshold` (optional) — temperature at which flammable gas ignites in this biome
- In Coal Works bands, flammable gas cells (from material-gas-roster) check nearby fire/lava/spark each tick
- Ignition consumes the gas cell, produces fire, and enqueues a capped explosion (radius ≤ 3)
- Per-tick ignition cap (max N gas cells ignite per tick) to prevent chain reactions from dominating the tick
- Threshold and cap come from `BiomeMaterialBehaviorRegistry` entry for the cell's band; default nil = no biome-specific gas ignition
- Same seed = identical ignition pattern; deterministic replay

Out of scope:
- New `Material` enum case for "coal gas" — uses flammable gas from material-gas-roster
- Electric spark source — belongs to biome-conductive-metals (separate sub-goal)
- Gas spread, dissipation, toxicity — belongs to material-gas-roster

## Acceptance

- [ ] Flammable gas cell in Coal Works band ignites when adjacent to fire/lava (test with seeded run)
- [ ] Ignition produces fire + capped explosion (radius ≤ 3)
- [ ] Per-tick ignition cap enforced (no unbounded chain reaction)
- [ ] No gas ignition in biomes where override is nil (Frozen Vault, Fungal Hollow, etc.)
- [ ] Same seed = identical ignition cells across runs (deterministic replay test)
- [ ] `swift test --parallel -c release` passes; no new test over 3 s

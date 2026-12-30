---
id: biome-material-behaviors
runner: claude
title: Biome-specific material behaviors
status: todo
priority: 42
complexity: 3
epic: materials
depends: [biome-material-behavior-registry, biome-snowy-ice-formation, biome-coal-gas-ignition, biome-fungal-spread, biome-conductive-metals]
blocked-by: []
areas: [sim-rules, world]
group: biome-material-behaviors
---

## Why

8 biomes exist in config but share identical material physics. Noita-likeness requires biome-specific reactions: water freezes in snowy depths, coal gas ignites, fungal matter spreads, hiisi bases conduct electricity. High player-visible variety per biome; makes descent feel like distinct worlds. Serves PLAN.md pillar 1 (Living material world).

## Scope

This parent aggregates five independently deliverable sub-goals. No additional code changes in this parent goal; delivery is the merge of all sub-goals.

Sub-goals:
- **biome-material-behavior-registry** — `BiomeMaterialBehavior` registry keyed by `CaveBiomeBand`, per-biome reaction overrides (freeze temp, ignition threshold, growth rate, conductivity), data-driven via biome config
- **biome-snowy-ice-formation** — water → ice in Frozen Vault band below a y threshold, melts near lava; uses `MaterialThermalModel` temperature field
- **biome-coal-gas-ignition** — flammable gas pockets in Coal Works bands ignite from fire/sparks; uses `material-gas-roster` gas mechanics
- **biome-fungal-spread** — slime/fungal matter spreads to adjacent organic cells over time in Fungal Hollow; uses existing `slime` material
- **biome-conductive-metals** — gold/steel conduct electricity from spark sources in Crystal Lab band; uses `material-electricity` charge state

Out of scope:
- New `Material` enum cases (coal gas, ElectricSpark) — deferred to `material-roster-breadth` or separate goals
- New biome types ("Hiisi" not in roster; maps to Crystal Lab acceptance)
- Ambient light/color per biome — belongs to `world-biome-registry`
- Creature placement in biomes — belongs to `biome-creature-rosters` (merged)

## Acceptance

- [ ] `BiomeMaterialBehavior` registry entry per biome band; lookup O(1), deterministic, same seed = identical entries
- [ ] Snowy biome: water → ice at y < threshold, melts near lava; deterministic replay across band boundary
- [ ] Coal biome: flammable gas pockets ignite from fire/sparks; per-tick ignition cap enforced
- [ ] Fungal biome: slime spreads to adjacent organic cells over time; same seed = identical spread
- [ ] Crystal Lab band: gold/steel conduct electricity from spark sources; insulators stop spread
- [ ] Band boundaries blend behavior over `transitionRows` (1-2 world rows), not a full chunk
- [ ] `swift test --parallel -c release` passes on each integration; no digest/rules version change unless material behavior changes existing digest

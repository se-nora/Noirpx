---
id: biome-conductive-metals
title: Gold and steel conduct electricity in Crystal Lab band
status: todo
priority: 47
complexity: 7
epic: materials
depends: [biome-material-behavior-registry, material-electricity]
blocked-by: []
areas: [sim-rules, world]
runner: claude
group: biome-material-behaviors
---

## Why

Crystal Lab (level 8) is the high-tech tier but gold and steel are inert. Conductive metals that carry electricity from spark sources make the lab biome mechanically hazardous and distinct. Serves PLAN.md pillar 1 (Living material world). Maps acceptance "Hiisi biome" to Crystal Lab.

## Scope

Add biome-specific electrical conduction for gold/steel in Crystal Lab:

- `BiomeMaterialBehavior.conductivity` (optional) — whether gold/steel conduct electricity in this biome
- In Crystal Lab bands, a spark source adjacent to `.gold` or `.solid` (steel-like rock) propagates charge along connected conductive cells
- Charge propagates up to N cells per tick with distance falloff; insulators (rock, ice, empty) stop propagation
- Conductive cells carry charge for one tick then discharge (no persistent charge state needed at this slice)
- Conductivity comes from `BiomeMaterialBehaviorRegistry` entry for the cell's band; default nil = no biome-specific conduction
- Same seed = identical conduction path; deterministic replay

Out of scope:
- New `ElectricSpark` Material case — uses existing `fire`/`lava` as spark sources; `material-electricity` adds spark mechanics
- Persistent per-cell charge state — deferred to material-electricity full implementation
- Shock damage to player/creatures — belongs to creature-defenses-and-status

## Acceptance

- [ ] Spark source adjacent to `.gold` in Crystal Lab band propagates charge through connected gold/steel cells (test with seeded run)
- [ ] Charge stops at insulators (rock, ice, empty, water)
- [ ] Per-tick propagation cap enforced (no unbounded spread)
- [ ] No conduction in biomes where override is nil (Coal Works, Frozen Vault, etc.)
- [ ] Same seed = identical conduction path across runs (deterministic replay test)
- [ ] `swift test --parallel -c release` passes; no new test over 3 s

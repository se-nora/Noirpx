---
id: biome-fungal-spread
title: Fungal matter spreads to adjacent organic cells in Fungal Hollow
status: todo
priority: 46
track: noita
depends: [biome-material-behavior-registry]
blocked-by: []
areas: [sim-rules, world]
group: biome-material-behaviors
---

## Why

Fungal Hollow (level 6) has high slime and magicLiquid density but no spreading fungal behavior. Slime spreading to adjacent organic cells (water, blood, slime, oil) over time makes the fungal biome feel alive and encroaching. Serves PLAN.md pillar 1 (Living material world).

## Scope

Add biome-specific growth behavior for slime in Fungal Hollow:

- `BiomeMaterialBehavior.growthRate` (optional) — probability per tick that slime spreads to an adjacent organic cell
- Organic targets: `water`, `blood`, `slime`, `oil`, `magicLiquid` (materials with density > 0.5 or organic tag)
- In Fungal Hollow bands, slime cells attempt to spread: each tick, for each adjacent organic cell, roll against growthRate; on success, target cell becomes slime
- Growth is capped per tick (max N spreads per slime cell) to bound performance
- Rate and cap come from `BiomeMaterialBehaviorRegistry` entry for the cell's band; default nil = no biome-specific spread
- Same seed = identical spread pattern; deterministic replay

Out of scope:
- New `Material` case for "fungal matter" — uses existing `slime`
- Spore gas cloud — belongs to material-gas-roster
- Creature fungal interaction — belongs to creature-material-trails

## Acceptance

- [ ] Slime cell in Fungal Hollow band spreads to adjacent water/blood/oil/slime/magicLiquid over time (test with seeded run)
- [ ] Growth probability matches registry `growthRate`; per-tick cap enforced
- [ ] No spread in biomes where override is nil (Coal Works, Frozen Vault, etc.)
- [ ] Same seed = identical spread cells across runs (deterministic replay test)
- [ ] Band boundary: cells within 1 chunk of boundary use blended growthRate
- [ ] `swift test --parallel -c release` passes; no new test over 3 s
---
id: biome-material-behavior-registry
title: BiomeMaterialBehavior registry keyed by biome band
status: todo
priority: 43
track: noita
depends: [material-thermal-model, material-gas-roster, world-biome-registry]
blocked-by: []
areas: [sim-rules, world]
group: biome-material-behaviors
---

## Why

Materials behave identically in every biome today. A `BiomeMaterialBehavior` registry keyed by `CaveBiomeBand` lets each biome override reaction parameters (freeze temp, ignition threshold, growth rate, conductivity) while reusing existing `MaterialBehavior` movement logic. Data-driven via biome config, deterministic, same seed = identical overrides.

## Scope

Add `BiomeMaterialBehavior` type and registry:

- `BiomeMaterialBehavior` struct: per-biome overrides for freezeThreshold, ignitionThreshold, growthRate, conductivity, each optional (nil = base material behavior)
- `BiomeMaterialBehaviorRegistry` keyed by biome name and by `CaveBiomeBand`; O(1) lookup `entry(for:)`; populated from `CaveBiomeRoster` 8 specs at init (deterministic, no RNG)
- Each band in `CaveBiomeConfig` carries an optional `behaviorOverrides: BiomeMaterialBehavior?`
- `Simulation.resolve(for:)` consults the registry for the cell's band; overrides modify reaction parameters without changing movement or material identity
- No new `Material` enum cases; works with existing 18 materials
- Same seed + height → bit-identical registry entries

Out of scope:
- New gas/material types (coal gas, ElectricSpark) — deferred to material-roster-breadth
- Ambient light/color — belongs to world-biome-registry
- Runtime tick integration of individual behaviors — belongs to each biome sub-goal

## Acceptance

- [ ] `BiomeMaterialBehaviorRegistry.entry(for:)` returns overrides per biome band; O(1), deterministic
- [ ] All 8 roster biomes registered; lookup by band name and by `CaveBiomeBand` both work
- [ ] Overrides optional; nil override = base material behavior unchanged
- [ ] Same seed + height → bit-identical registry entries (deterministic replay test)
- [ ] `swift test --parallel -c release` passes; registry tests added
- [ ] No digest or rules version change (behavior parameters are not part of cell state)

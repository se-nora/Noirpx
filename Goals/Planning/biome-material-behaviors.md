---
id: biome-material-behaviors
title: Biome-specific material behaviors
status: planning
priority: 42
track: noita
depends: [world-biome-variety, material-thermal-model, material-gas-roster]
blocked-by: []
areas: [sim-rules, world]
---

## Why
8 biomes exist in config but share identical material physics. Noita-likeness requires biome-specific reactions: water freezes in snowy depths, coal gas ignites, fungal matter spreads, hiisi bases conduct electricity. High player-visible variety per biome; makes descent feel like distinct worlds.

## Scope
- `BiomeMaterialBehavior` registry keyed by `CaveBiomeBand`
- Per-biome reaction overrides: freeze temp, ignition threshold, growth rate, conductivity
- Temperature field from `MaterialThermalModel`
- Gas pocket ignition in coal bands
- Fungal spread on organic materials
- Ice formation in snowy biomes
- Data-driven via biome config

## Acceptance
- [ ] Snowy biome: water → ice at y < threshold, melts near lava
- [ ] Coal biome: coal gas (new material) ignites from fire/sparks
- [ ] Fungal biome: fungal matter spreads to adjacent organic cells over time
- [ ] Hiisi biome: gold/steel conducts electricity from `ElectricSpark` material
- [ ] Same seed = identical biome behaviors; transitions at band boundaries blend 1-chunk
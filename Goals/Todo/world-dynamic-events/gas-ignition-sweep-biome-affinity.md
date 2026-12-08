---
id: gas-ignition-sweep-biome-affinity
title: Gas ignition sweep biome affinity registry
status: todo
priority: 52
complexity: 4
track: noita
depends: [world-dynamic-events-scheduler, world-dynamic-events-biome-registry, gas-ignition-sweep-kind]
blocked-by: []
areas: [sim-rules, worldgen]
runner: claude
group: world-dynamic-events-gas
---

## Why

Biome-specific tuning for `gasIgnitionSweep` event frequency, intensity, and region sizing. High-flammable biomes (Collapsed Mine, Coal Works, Ember Shafts) should see more frequent and intense gas ignition sweeps, while biomes with no flammable materials should never fire this event. Uses the biome event registry infrastructure from `world-dynamic-events-biome-registry`.

## Scope

### Files to create / modify
- `Sources/SimulationCore/Session/WorldEventScheduler.swift` — integrate biome config into plan generation for `gasIgnitionSweep` (reads `BiomeEventConfig` from `world-dynamic-events-biome-registry`)

### Implementation details
- Define `GasIgnitionSweepBiomeConfig` as the gas-specific override layer on top of `BiomeEventConfig` (from `world-dynamic-events-biome-registry`) with fields:
  - `weight: Double` — relative frequency multiplier (0.0 = never)
  - `baseIntervalTicks: UInt64` — base attempt interval per active chunk
  - `intensityRange: ClosedRange<Int>` — scales region radius (base 8 ± intensity)
  - `maxExplosionsPerEvent: Int` — overrides default 16 cap for this biome
- Registry populated at `WorldEventScheduler.init` from biome config passed to `CaveRun.init`
- Per-biome configs (matching PO decision):
  - Collapsed Mine (level 2): weight 1.0, interval 400, intensity 0...2, maxExplosions 16
  - Coal Works (level 3): weight 1.0, interval 400, intensity 0...2, maxExplosions 16
  - Ember Shafts (level 7): weight 1.0, interval 400, intensity 1...3, maxExplosions 20
  - Other biomes with any flammable material: weight 0.15, interval 1200, intensity 0...0, maxExplosions 8
  - Biomes with zero flammable density: weight 0.0 (never fires)
- Scheduler's `generatePlan` uses biome config for each level/band when scheduling `gasIgnitionSweep` entries

### Non-Goals
- Viewport-proximity region selection (handled by `gas-ignition-sweep-viewport-proximity`)
- Core handler logic (handled by `gas-ignition-sweep-kind`)

## Acceptance

- `GasIgnitionSweepBiomeConfig` registry exists and is populated from biome config
- Scheduler's `generatePlan` produces different `gasIgnitionSweep` densities per biome
- Fixture test: Collapsed Mine generates ~2.5× more events than a low-flammable biome over 600 ticks
- Weight 0.0 biomes never produce `gasIgnitionSweep` events
- Intensity correctly scales region radius in generated plan
- Digest stable across runs with same seed

## Result
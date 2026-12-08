---
id: gas-ignition-sweep-kind
title: Gas ignition sweep event kind + handler
status: todo
priority: 51
complexity: 5
track: noita
depends: [world-dynamic-events-scheduler]
blocked-by: []
areas: [sim-rules]
runner: claude
group: world-dynamic-events-gas
---

## Why

Core implementation of the `gasIgnitionSweep` event kind. Adds the enum case to `WorldEventKind` (defined in `world-dynamic-events-scheduler`) and the kind handler in `WorldEventAdvance.swift` that scans a 16×16 region for flammable materials and enqueues small explosions. This is the first slice — enables the event to fire with a fixed region (viewport proximity and biome affinity come in sibling sub-goals).

## Scope

### Files to create / modify
- `Sources/SimulationCore/Session/WorldEventAdvance.swift` — add `handleGasIgnitionSweep` kind handler
- `Sources/SimulationCore/Session/WorldEventScheduler.swift` — add `gasIgnitionSweep` case to `WorldEventKind` enum

### Implementation details
- Handler receives: event region (16×16 `CellPosition` bounds: center ± 8 in x and y), scheduler RNG (`SplitMix64`), current tick, `Simulation` reference for `materialAt` and `pendingExplosions` append
- Scan region in deterministic order (y-then-x, bottom-to-top) for cells where `material != .empty` and (`MaterialBehavior.forMaterial(material).ignitionThreshold ?? 0 > 0` OR `material == .gunpowder`)
- For each qualifying cell: roll scheduler RNG for 35% ignition probability (`rng.next() % 100 < 35`)
- If roll succeeds: `simulation.pendingExplosions.append(ExplosionInput(center: cell, radius: 2, power: 50))` — power 50 ensures heat falloff reaches ignition thresholds (pitch 100, oil 80, blood 60) and `power - hardness > 0` for oil/blood
- Stop scanning/enqueueing once 16 explosions have been queued for this event (hard cap)
- The scheduler's `advanceWorldEvents` will pass the event to this handler at the fixed tick pipeline point (before material tick)
- Explosions go into `pendingExplosions` queue; chained explosions processed up to dedicated `maxChainDepth = 3` for this event type (separate from global `maxChainDepth = 8`)

### Non-Goals
- Biome affinity weights (handled by `gas-ignition-sweep-biome-affinity`)
- Viewport-proximity region selection (handled by `gas-ignition-sweep-viewport-proximity`)
- HUD integration (handled by `world-dynamic-events-hud`)

## Acceptance

- `WorldEventKind.gasIgnitionSweep` case exists and compiles
- Kind handler `handleGasIgnitionSweep` implemented and called by scheduler
- In a fixture run with known flammable cells in region: explosions enqueued at correct positions
- 35% ignition probability verified via seeded RNG (deterministic rolls)
- Hard cap of 16 explosions per event enforced
- Chain depth cap of 3 respected (test with gunpowder chain)
- Explosion power 50 correctly ignites flammable neighbors via heat falloff
- Digest stable across 3 runs with same seed

## Result
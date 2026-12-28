---
id: world-dynamic-events-gas
runner: claude
title: Gas ignition sweep event
status: todo
priority: 50
complexity: 2
track: noita
depends: [world-dynamic-events-scheduler, gas-ignition-sweep-kind, gas-ignition-sweep-biome-affinity, gas-ignition-sweep-viewport-proximity, gas-ignition-sweep-tests]
blocked-by: []
areas: [sim-rules]
group: world-dynamic-events
---

## Why

`gasIgnitionSweep` event type: iterates a 16×16 region, enqueues small explosions (radius 2, power 1) at flammable materials (pitch, oil, blood, gunpowder). Uses the existing `pendingExplosions` queue and `ExplosionInput` path. Adds run variety and "world feels alive" via viewport-proximity events (per 2026-11-25 feedback). Serves the Noita-likeness pillars: reactive world, emergent chain reactions.

## Scope

Parent umbrella for the gas ignition sweep implementation. Sub-goals deliver:

- `gas-ignition-sweep-kind`: Add `gasIgnitionSweep` case to `WorldEventKind` (created by `world-dynamic-events-scheduler`); implement kind handler in `WorldEventAdvance.swift` that scans a 16×16 region for cells with `ignitionThreshold ≤ 100`, rolls 35% ignition probability per cell, enqueues `ExplosionInput(center, radius: 2, power: 1)` up to a hard cap of 16 explosions per event. Uses scheduler's salted RNG for region selection and ignition rolls. Respects dedicated `maxChainDepth = 3` for this event type (vs global 8).

- `gas-ignition-sweep-biome-affinity`: Biome affinity registry for `gasIgnitionSweep`. Base weights: Collapsed Mine, Coal Works, Ember Shafts = 1.0; other biomes with any flammable material = 0.15; biomes with zero flammable density = 0.0 (never fires). Frequency: 1 attempt per 400 simulation ticks per active chunk in high-flammable biomes, scaled by weight elsewhere. Depends on `world-dynamic-events-biome-registry` for the biome config infrastructure.

- `gas-ignition-sweep-viewport-proximity`: Viewport-proximity region selection. Region is a fixed 16×16 area centered on a random cell within the player's loaded chunk radius ±1 chunk (must intersect at least one active chunk). Uses `activeChunks` passed to `CaveRun.advance` for proximity bias. Depends on `world-dynamic-events-viewport-targeting` for viewport proximity infrastructure.

- `gas-ignition-sweep-tests`: Deterministic fixture tests: event fires in seeded run, explosions occur at flammable cells, chain depth cap of 3 respected, digest stable across runs, explosion count ≤ 16, biome weight scaling verified.

## Non-Goals

- New materials, new physics, new spell interactions
- Cross-version replay, cross-device determinism, save/replay of event state
- Resident-mode parity (resident mode is intentionally non-deterministic)
- Procedural event chaining beyond the dedicated depth cap

## Acceptance

All sub-goals merged and passing their acceptance criteria. The game has:
- `gasIgnitionSweep` event kind registered and firing in seeded runs
- Explosions at flammable cells (pitch, oil, blood, gunpowder) with 35% probability
- Hard cap of 16 explosions per event
- Dedicated chain depth cap of 3 respected
- Biome affinity weights applied (high-flammable biomes fire more often)
- Viewport-proximity region selection (events happen near player)
- Same seed + 600 ticks → identical event schedule and digest (same build)

## Result
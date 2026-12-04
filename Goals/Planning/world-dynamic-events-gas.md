---
id: world-dynamic-events-gas
title: Gas ignition sweep event
status: planning
priority: 50
track: noita
depends: [world-dynamic-events-scheduler, material-reactions]
blocked-by: []
areas: [sim-rules]
group: world-dynamic-events
---

## Why

`gasIgnitionSweep` event type: iterates a region, enqueues explosions at flammable materials (steam, oil, pitch, gunpowder). Needs material behavior for flammables to be usable.

## Scope

- Add `gasIgnitionSweep` to `WorldEventKind`
- Kind handler in `WorldEventAdvance.swift`: scan region for flammable materials, enqueue `ExplosionInput` at each (radius 2, power 1), respect `maxChainDepth`
- Biome affinity: volcanic/industrial biomes
- Uses existing `pendingExplosions` / `ExplosionRingBuffer` path

## Acceptance

- Event fires in fixture, explosions occur at flammable cells, chain depth respected
- Digest stable across runs
- Default tier green

## Result
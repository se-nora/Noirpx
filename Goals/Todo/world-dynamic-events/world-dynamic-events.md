---
id: world-dynamic-events
title: Seeded world events (cave-in, flood pulse, gas sweep, debris shower)
status: todo
priority: 45
complexity: 3
track: noita
depends: [world-dynamic-events-scheduler, world-dynamic-events-hud, world-dynamic-events-gas, world-dynamic-events-debris, world-dynamic-events-debris-tests, world-dynamic-events-biome]
blocked-by: []
areas: [sim-rules, worldgen, hud]
group: world-dynamic-events
runner: claude
---

## Why

Runs currently vary only by seed layout; Noita-like runs have timed world events (quakes, floods, gas waves, debris showers). This is the cheapest large lever on run variety and "world feels alive" (matches the 2026-11-25 feedback about the world feeling alive when things happen near the player). Events are batches of existing commands (explosions, debris spawns, material writes) — no new physics.

## Scope

Parent umbrella goal for seeded, tick-scheduled world events in CaveRun. Sub-goals deliver:

- `world-dynamic-events-scheduler`: Event scheduler core + `caveIn` (ceiling collapse + rock/sand writes + explosion batch) + `floodPulse` (water injection wave). Deterministic schedule from salted RNG stream. No HUD yet.
- `world-dynamic-events-hud`: HUD event banner/flash via `DisplayListState.eventBanner` (≥5 s = 300 ticks visible), presentation test.
- `world-dynamic-events-gas`: `gasIgnitionSweep` event type (iterates region, enqueues explosions at flammable materials — needs steam/oil/pitch/gunpowder behavior).
- `world-dynamic-events-debris`: `fallingDebrisShower` event type (rigid-body shower from ceiling, uses `RigidBodyCommand.spawn`).
- `world-dynamic-events-biome`: Biome-affinity tuning (registry, no tall world needed), player-proximity targeting using viewport (works today), and cross-band event persistence in tall world (requires `world-continuous-descent`). Split into `world-dynamic-events-biome-registry`, `world-dynamic-events-viewport-targeting`, and `world-dynamic-events-biome-tall-persistence`.

The scheduler uses its own salted SplitMix64 stream (`seed &+ eventSalt`) so event scheduling never perturbs the material RNG stream. Events fire at fixed points in `CaveRun.advance` (before material tick), enqueue commands for the current tick via existing budgets. Schedule is generated at `CaveRun.init` per level (regenerated on `nextLevel`). Same-build replay determinism is a hard criterion; cross-version/cross-device replay is explicitly NOT a criterion.

## Acceptance

All sub-goals merged and passing their acceptance criteria. The game has:
- Cave-in events: ceiling region clears, rock/sand writes, explosion batch, debris particles
- Flood pulse events: water injection wave from a source region
- Gas ignition sweep: explosions at flammable materials in a region
- Falling debris shower: rigid bodies spawn at ceiling, fall, collide, despawn
- HUD banner visible for ≥5 s (300 ticks) after each event fires
- Biome-affinity registry (one entry per biome) and viewport-proximity targeting in tall world
- Same seed + 600 ticks → identical event schedule and digest (same build)

## Non-Goals

- New materials, new physics, new spell interactions
- Boss-triggered events
- Cross-version replay, cross-device determinism, save/replay of event state
- Resident-mode parity (resident mode is intentionally non-deterministic)
- Procedural event chaining (cascades modeled as single multi-phase event)

## Result
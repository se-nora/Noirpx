---
id: particle-debris-system
title: Particle and debris system for explosions and material interactions
status: planning
priority: 18
track: noita
depends: [sim-explosion-queue-ring]
blocked-by: []
areas: [sim-engine, rendering]
---

## Why

PLAN.md pillar 1 (living material world) lists "flying debris (`particles-debris`)" as missing. Explosions and violent material reactions (fire+oil, lava+water) should produce visible debris particles that follow physics, collide with terrain, and fade. Currently `sim-explosion-queue-ring` (p30, ready) provides only the explosion event queue infrastructure; no particles are emitted or simulated.

## Scope

**Core (SimulationCore):**
- `DebrisParticle` struct: position (sub-cell), velocity, material, lifetime, rotation, size
- `DebrisParticle.tick(dt:)` — advances position, applies gravity, handles material collision (bounce/stop/embed), decrements lifetime
- `Simulation.spawnDebris(at: CellPosition, material: Material, count: Int, velocitySpread: Float, rng: inout SplitMix64)` — called from explosion resolution and violent reactions
- Per-tick debris list in `Simulation` (like `castEvents`), drained by host each tick

**Rendering (GamePresentation):**
- Debris render pass in `MetalRenderer`: draws debris as textured quads or colored triangles using material color + emissive
- Debris batches by material for draw call efficiency
- Respects lighting composite (emissive materials glow, others take light)

**Integration:**
- Hook into `sim-explosion-queue-ring` explosion resolution to spawn debris
- Hook into material reaction system (when implemented) for reaction debris
- Sandbox scenario demonstrating explosion debris and lava-water steam explosion debris

## Acceptance

- `sim-explosion-queue-ring` explosion spawns 20–50 debris particles of the exploded material and surrounding materials
- Debris particles fall with gravity, bounce off solid terrain, embed in powders/liquids, fade over 60–180 ticks
- Debris is deterministic for same seed, inputs, explosion position
- Sandbox scenario `ExplosionDebris` runs 300 ticks, shows debris from a scripted explosion, renders to MP4 via `CaptureComparison`
- `swift test --parallel -c release` passes; no regressions to existing explosion tests

## Result

Written at delivery.
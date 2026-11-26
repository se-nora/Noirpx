---
id: audio-event-velocity
title: Add velocity field to AudioEvent for Doppler
status: planning
priority: 36
track: noita
depends: [audio-core]
blocked-by: []
areas: [audio, sim-rules]
group: audio-engine
---

## Why

Doppler pitch shift requires both source velocity and listener velocity. The `audio-spatial` goal (0.93.0) added listener-relative panning/distance but `AudioEvent` lacks a velocity field. Adding it now unblocks Doppler implementation and is a one-time simulation contract change.

## Scope

- **AudioEvent** (`Sources/SimulationCore/Session/AudioEvent.swift`):
  - Add `velocity: CellVelocity?` to all 5 positional cases: `.explosion`, `.spellCast`, `.creatureHurt`, `.creatureDeath`, `.materialContact`
  - `CellVelocity` = `struct { let dx: Int8; let dy: Int8 }` (cells/tick, fits in Int8 for typical speeds)
  - `.ambientBed` remains positionless, no velocity
  - Update `AudioEvent.position` computed property (unchanged)
- **Simulation emit sites** (`Sources/SimulationCore/Session/Simulation.swift`):
  - `applyExplosion`: velocity = `(0, 0)` (explosions are instantaneous)
  - `spawnProjectile`: velocity = projectile's initial velocity (from blueprint)
  - `emitCreatureHurtAudio`: velocity = creature's current velocity (from `Creature` component)
  - `emitCreatureDeathAudio`: velocity = creature's velocity at death
  - `emitMaterialContactAudio`: velocity = relative velocity of colliding materials (from reaction)
- **Tests** (`Tests/SimulationCoreTests/AudioEventTests.swift`):
  - Verify velocity field round-trips in construction/equality/hashing
  - Verify emit sites populate velocity (mock Simulation, check event)

Out of scope: Doppler computation (next goal), listener velocity (host-side), occlusion.

## Acceptance

- `AudioEvent` compiles with `velocity` on all positional cases
- All 5 emit sites in `Simulation.swift` pass non-nil `velocity` matching expected semantics
- `AudioEventTests`: velocity field tested for construction, equality, hashing, Sendable
- `AudioPlaybackHookTests`: recorded events have correct velocity values
- Digest parity test still passes (velocity is sidecar state, not in snapshot)
- `swift test --parallel -c release` green

## Non-Goals

- Doppler pitch shift calculation
- Listener velocity tracking
- Material-grid occlusion
- Changes to `AudioPlayback` protocol (still takes `AudioEvent`)

## Result
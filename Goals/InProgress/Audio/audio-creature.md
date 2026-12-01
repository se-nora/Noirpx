---
id: audio-creature
title: Hook creature hurt/death → audio events
status: inprogress
priority: 24
track: noita
depends: [audio-core, creatures]
blocked-by: []
areas: [audio, sim-rules]
group: audio
---

## Why

Creature hurt and death sounds provide combat feedback. Depends on the `creatures` goal which defines creature framework.

## Scope

- In `creatures` implementation (future goal), call `simulation.audioPlayback?.play(.creatureHurt(...))` on damage and `.creatureDeath(...)` on death
- Event payload: creature ID, position, damage (for hurt), tick
- No asset loading here; assets in `audio-assets`

## Acceptance

- When `creatures` is implemented, hurt/death sounds play at creature position
- No audio events emitted before `creatures` exists

## Non-Goals

- Defining the creature framework itself (see `creatures`)

## Result

Wired creature hurt/death audio events through `CaveRun.advanceCreatures()`:

- Extended `Simulation.emitCreatureHurtAudio(creatureId:position:damage:velocity:)` and `emitCreatureDeathAudio(creatureId:position:velocity:)` to accept `velocity: CellVelocity` instead of hardcoded `CellVelocity.zero`
- Wired `emitCreatureHurtAudio` at projectile damage site (~line 391), explosion damage site (~line 402), and material-hazard damage site in `CaveRun.advanceCreatures()` when `result.healthDamage > 0`
- Wired `emitCreatureDeathAudio` in death block when `wasAlive && !creature.alive` transition occurs
- Added `mutateSimulation(_:)` test helper on `CaveRun` for mutating access to private `simulation`
- Added `internal mutating func killCreature(id:)` helper on `CaveRun` for tests
- Converted `creature.velocity` (SIMD2<Int32>) to `CellVelocity` via `Int8(clamping:)`
- Added 7 wiring tests in `AudioPlaybackHookTests.swift`:
  - `testCaveRunProjectileHitEmitsCreatureHurtAudio`
  - `testCaveRunExplosionEmitsCreatureHurtAudio`
  - `testCaveRunCreatureDeathEmitsCreatureDeathAudio`
  - `testCaveRunAlreadyDeadNoDeathAudio`
  - `testCaveRunImmuneDamageNoCreatureHurtAudio`
  - `testCaveRunMaterialHazardEmitsCreatureHurtAudio`
  - `testCaveRunDigestParityWithAudioPlayback`
- All tests pass (`swift test --parallel -c release`); quick checks pass (`scripts/checks.sh . --quick`)
- `blocked-by: [creatures]` cleared — both `audio-core` (0.73.0) and `creatures` (0.48.0) merged on main
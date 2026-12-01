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

Merged: wired creature hurt/death audio events through `CaveRun.advanceCreatures()`:
- `Simulation.emitCreatureHurtAudio(creatureId:position:damage:velocity:)` and `emitCreatureDeathAudio(creatureId:position:velocity:)` accept `velocity: CellVelocity`
- Hurt audio wired at projectile, explosion, and material-hazard damage sites (gated on `result.healthDamage > 0`)
- Death audio wired on `wasAlive && !creature.alive` transition (alive→dead only)
- 7 wiring tests added in `AudioPlaybackHookTests.swift`
- Full test suite passes (`swift test --parallel -c release`); quick checks pass (`scripts/checks.sh . --quick`)
- Digest parity verified (audio sidecar state does not affect `sessionDigest`)

Unverified:
- End-to-end velocity value assertion on creature hurt/death events (payload plumbing exists via `Int8(clamping:)` conversion; not asserted in test)
- Physical-device audio latency and spatial quality (requires iPhone hardware)
- Long-running session stability under memory pressure
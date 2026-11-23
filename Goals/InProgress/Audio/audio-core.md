---
id: audio-core
title: Audio event enum + playback protocol in SimulationCore
status: inprogress
priority: 24
track: noita
depends: []
blocked-by: []
areas: [audio, sim-rules]
group: audio
---

## Why

PLAN.md pillar 6 (Presentation) lists audio as missing. The simulation core
needs a platform-independent contract so the host can play sounds for
explosions, spell casts, creature hurt/death, material contacts, and ambient
biome beds. This follows the existing pattern of `ExplosionDamageEvent`,
`BlastFlash`, and `lastProjectilePaths` — presentation-only events emitted
during the tick.

## Scope

Add to `Sources/SimulationCore/`:
- `AudioEvent.swift` — `enum AudioEvent: Equatable, Sendable` with cases:
  - `explosion(center: CellPosition, power: Int, tick: UInt64)`
  - `spellCast(origin: CellPosition, spellId: String, tick: UInt64)`
  - `creatureHurt(creatureId: UInt64, position: CellPosition, damage: Int, tick: UInt64)`
  - `creatureDeath(creatureId: UInt64, position: CellPosition, tick: UInt64)`
  - `materialContact(material: Material, position: CellPosition, intensity: UInt8, tick: UInt64)` (for water splash, fire crackle, etc.)
  - `ambientBed(biome: String, tick: UInt64)` (positionless; triggered on biome enter)
- `AudioPlayback.swift` — `protocol AudioPlayback: Sendable` with:
  - `func play(_ event: AudioEvent)` — non-blocking, safe to call from simulation tick
  - Default no-op implementation in SimulationCore for testing
- Emit events in `Simulation.advance()`:
  - Explosion: already sets `lastExplosionDamage` → also emit `.explosion`
  - Spell cast: `Simulation.spawnProjectile()` → emit `.spellCast`
  - Creature hurt/death: new hook points in `CaveRun` or `Simulation` (placeholder, wired later)
  - Material contact: new hook in material behavior resolution (placeholder, wired later)
  - Ambient: `CaveRun.enterSanctuary()` / `exitSanctuary()` / level transition (placeholder)

No platform dependencies. No asset loading. No spatial audio.

## Acceptance

- `AudioEvent` enum and `AudioPlayback` protocol compile in SimulationCore with zero imports from Metal, SwiftUI, AVFoundation, or Foundation networking.
- `Simulation` has an optional `audioPlayback: AudioPlayback?` property (nil by default).
- Unit test `AudioEventTests`:
  - Construct each `AudioEvent` case with valid payloads
  - Verify `Sendable` conformance
  - Verify equality/hashing
- Unit test `AudioPlaybackHookTests`:
  - Inject a mock `AudioPlayback` into `Simulation`
  - Advance a tick with a known explosion → verify `play(.explosion(...))` called with correct center, power, tick
  - Advance a tick with a spell cast → verify `play(.spellCast(...))` called
  - Verify calls are non-blocking (mock records call order, no semaphore wait)

## Non-Goals

- Actual sound playback (see `audio-host-engine`)
- Material contact event wiring (see `audio-material-contact`, needs `material-reactions`)
- Creature hurt/death event wiring (see `audio-creature`, needs `creatures`)
- Ambient bed per biome (see `audio-ambient`, needs `biome-roster-expansion`)
- Spatial audio (see `audio-spatial`)

## Result
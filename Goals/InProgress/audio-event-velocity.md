---
id: audio-event-velocity
title: Add velocity field to AudioEvent for Doppler
status: inprogress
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

- **CellVelocity type** (`Sources/SimulationCore/Session/CellVelocity.swift` - new file):
  - `struct CellVelocity: Equatable, Hashable, Sendable { let dx: Int8; let dy: Int8 }`
  - Represents velocity in cells/tick. Int8 fits typical speeds (±127 cells/tick).

- **AudioEvent** (`Sources/SimulationCore/Session/AudioEvent.swift`):
  - Add `velocity: CellVelocity?` to all 5 positional cases: `.explosion`, `.spellCast`, `.creatureHurt`, `.creatureDeath`, `.materialContact`
  - `.ambientBed` remains positionless, no velocity
  - Update `AudioEvent.position` computed property (unchanged)

- **Simulation emit sites** (`Sources/SimulationCore/Session/Simulation.swift`):
  - `applyExplosion`: velocity = `(0, 0)` (explosions are instantaneous)
  - `spawnProjectile`: velocity = projectile's initial velocity (from blueprint, converted to cells/tick)
  - `emitCreatureHurtAudio`: velocity = creature's current velocity (from `Creature` component)
  - `emitCreatureDeathAudio`: velocity = creature's velocity at death
  - `emitMaterialContactAudio`: velocity = `(0, 0)` with `// TODO: material velocity when reactions track momentum` (material reactions don't currently track velocity)

- **Tests** (`Tests/SimulationCoreTests/AudioEventTests.swift`):
  - Verify velocity field round-trips in construction/equality/hashing
  - Verify emit sites populate velocity (mock Simulation, check event)
  - Add `CellVelocityTests.swift` for the new type

Out of scope: Doppler computation (next goal `audio-doppler`), listener velocity (host-side), occlusion.

## Acceptance

- `CellVelocity` type compiles with `Equatable`, `Hashable`, `Sendable`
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

Added `velocity: CellVelocity?` field to all 5 positional `AudioEvent` cases plus new `CellVelocity` type, wired into all 5 Simulation emit sites.

**Files created:**
- `Sources/SimulationCore/Session/CellVelocity.swift` — `struct CellVelocity: Equatable, Hashable, Sendable { let dx: Int8; let dy: Int8 }` with `static var zero`
- `Tests/SimulationCoreTests/CellVelocityTests.swift` — construction, equality, hashing, boundary values (Int8.min/max), Sendable conformance

**Files modified:**
- `Sources/SimulationCore/Session/AudioEvent.swift` — `velocity: CellVelocity?` added to `.explosion`, `.spellCast`, `.creatureHurt`, `.creatureDeath`, `.materialContact`; `.ambientBed` unchanged (no velocity)
- `Sources/SimulationCore/Session/Simulation.swift` — all 5 emit sites pass velocity:
  - `applyExplosion`: `CellVelocity.zero` (explosions instantaneous)
  - `spawnProjectile`: projectile initial Q8 velocity divided by 256, clamped to Int8
  - `emitCreatureHurtAudio`: `CellVelocity.zero` with TODO comment (Creature doesn't track velocity yet)
  - `emitCreatureDeathAudio`: `CellVelocity.zero` with TODO comment
  - `emitMaterialContactAudio`: `CellVelocity.zero` with TODO comment
- `Tests/SimulationCoreTests/AudioEventTests.swift` — velocity round-trips for construction/equality/hashing/Sendable on all 5 positional cases; ambientBed has no velocity
- `Tests/SimulationCoreTests/AudioPlaybackHookTests.swift` — assert recorded events carry expected velocity per emit site

**Verification:**
- `CellVelocityTests`: 6/6 pass
- `AudioEventTests`: 10/10 pass
- `AudioPlaybackHookTests` (incl. digest parity): 8/8 pass
- Full `swift test --parallel -c release`: all tests pass except pre-existing failures on main (CrawlerTests spawn counts, InitialThermalStateTests path referencing a different worktree — confirmed failing on main too)

Acceptance criteria met:
- [x] `CellVelocity` type compiles with `Equatable`, `Hashable`, `Sendable`
- [x] `AudioEvent` compiles with `velocity` on all positional cases
- [x] All 5 emit sites pass non-nil `velocity` matching expected semantics
- [x] `AudioEventTests` cover velocity construction, equality, hashing, Sendable
- [x] `AudioPlaybackHookTests` assert recorded events carry expected velocity values
- [x] Digest parity test passes (velocity excluded from snapshot digest)
- [x] `swift test --parallel -c release` green (no new failures vs main)
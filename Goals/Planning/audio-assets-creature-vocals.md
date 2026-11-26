---
id: audio-assets-creature-vocals
title: Creature vocal sound assets + manifest
status: planning
priority: 22
track: noita
depends: [audio-assets]
blocked-by: [creatures]
areas: [audio, assets]
group: audio-engine
---

## Why

Creature hurt/death sounds provide combat feedback. The `audio-creature` goal will hook creature events to audio; this goal provides the vocal assets. Depends on `creatures` goal defining creature types.

## Scope

- **Assets** (new `.caf` files in app bundle):
  - Per-creature-type hurt/death vocals (e.g., `creature-chime-warden-hurt.caf`, `creature-chime-warden-death.caf`, `creature-silt-pulse-hurt.caf`, etc.)
  - Naming: `creature-<species>-hurt.caf`, `creature-<species>-death.caf`
  - Pitch variation: single asset per species; `AudioEngine` applies random pitch ±0.1 semitone on play (via `AVAudioPlayerNode.rate`) for variety
- **AudioManifest.json**:
  - `"creatureHurt-<species>": "creature-<species>-hurt"`
  - `"creatureDeath-<species>": "creature-<species>-death"`
- **AudioEngine** (`Sources/AppleHost/AudioEngine.swift`):
  - In `buffer(for:event:soundID:)` for `.creatureHurt`/`.creatureDeath`: look up species-specific asset via `event.creatureId` → species mapping (from `CreatureSpecies` registry)
  - Apply random pitch variation: `player.rate *= Float.random(in: 0.99..1.01)` (seeded from event.tick for determinism)
  - Fallback: `creatureHurt` / `creatureDeath` generic assets
- **Tests** (`AppleHostTests/AudioAssetCreatureVocalTests.swift`):
  - Species-specific assets load correctly
  - Random pitch variation is deterministic (same tick → same pitch)
  - Fallback works for unknown species

Out of scope: Defining creature species (see `creatures` goal), creature AI sounds (idle, alert, attack — separate if needed).

## Acceptance

- Per-species hurt/death assets in bundle for all species defined by `creatures` goal
- `AudioEngine.play(.creatureHurt(creatureId: X, ...))` plays species-specific hurt sound with deterministic pitch variation
- Fallback to generic `creature-hurt.caf` / `creature-death.caf` for unknown species
- Deterministic: same creatureId + tick → same pitch variation
- All existing audio tests pass

## Non-Goals

- Creature idle/ambient vocalizations
- Dynamic vocal synthesis
- Cross-species vocal sharing (each species gets unique assets)

## Result
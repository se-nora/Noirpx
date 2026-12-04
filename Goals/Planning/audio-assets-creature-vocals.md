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

## Re-open note

Re-opened from `Goals/Dropped/` because the parent `audio-engine-foundation`
still lists it in `depends` and its Acceptance still requires creature vocal
assets, and the drop's revisit condition is met: `audio-creature` merged in
0.131.1, so hurt/death events are now emitted.

The drop's technical findings still hold and the refinement pass must resolve
them before this returns to Todo:
- `AudioEvent.creatureHurt` / `creatureDeath` carry `creatureId` but not the
  species, so the host cannot pick a per-species asset. Decide between adding
  species to the event (a SimulationCore contract change that touches the
  snapshot/digest) and a host-side creatureId -> species mapping fed by spawn
  data; the sim must stay audio-free and deterministic.
- Re-check the Scope above against the current code (`AudioEngine`,
  `AudioManifest.json`, the species catalog) and rewrite it; it predates the
  merged audio work.
- If per-species vocals are judged not worth the contract change, drop this
  again with a reason and remove it from `audio-engine-foundation`'s `depends`
  and Acceptance in the same merge.

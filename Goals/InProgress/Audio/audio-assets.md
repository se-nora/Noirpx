---
id: audio-assets
title: Sound asset bundle + loading
status: inprogress
priority: 24
track: noita
depends: [audio-host-engine]
blocked-by: []
areas: [audio, host]
group: audio
---

## Why

Playback engine exists but has no sounds. Need asset files (explosion, spell
cast, creature hurt/death, material contact, ambient beds) loaded into the
app bundle and available to `AudioEngine`.

## Scope

- Add original sound assets to `AppleHost/Resources/Audio/` (no copied game audio; original recordings):
  - `explosion.caf` — one-shots for small/medium/large explosions
  - `spell.caf` — per-spell-type cast sounds
  - `creature-hurt.caf`, `creature-death.caf`
  - `water-splash.caf`, `fire-crackle.caf`, `material-contact.caf`
  - `ambient-surface.caf`, `ambient-mine.caf`, ... (one per biome, loopable)
- `AudioAssetLoader.swift` — loads `.caf` files from bundle into `AVAudioPCMBuffer`
- `AudioEngine` uses loaded buffers for `play(_:)` instead of synthetic tones
- Asset metadata in `AudioManifest.json` mapping `AudioEvent` → asset path

## Acceptance

- Assets are in `AppleHost/Resources/Audio/` and included in the app bundle target
- `AudioAssetLoader.load(named:)` returns a valid `AVAudioPCMBuffer` for each asset
- `AudioEngine.play(.explosion(...))` plays the explosion buffer
- `AudioEngine.play(.spellCast(spellId: "fireball", ...))` selects spell-specific buffer by ID
- `AudioEngine.play(.ambientBed(biome: "surface", ...))` loops the surface ambient bed
- No missing-asset crash: unknown event → silent no-op with logged warning
- Asset total size bounded (target < 5 MB compressed)

## Non-Goals

- Procedural synthesis
- Streaming large ambient beds (load fully into memory is fine for now)
- Dynamic music transitions

## Result
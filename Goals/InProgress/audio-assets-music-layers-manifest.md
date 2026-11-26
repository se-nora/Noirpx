---
id: audio-assets-music-layers-manifest
title: Add AudioManifest.json with music stem entries
status: inprogress
priority: 15
track: noita
depends: [audio-assets-music-layers-assets]
blocked-by: []
areas: [assets]
group: audio-engine
---

## Why

Engine loads assets via manifest; without it, assets aren't discoverable. The manifest maps logical SoundID keys to asset filenames.

## Scope

- Add/extend `AppleHost/Resources/Audio/AudioManifest.json` with:
  - `"assets"`: 16 entries for music stems:
    - `"music-surface-base": "music-surface-base"`
    - `"music-surface-layer1": "music-surface-layer1"`
    - `"music-mine-base": "music-mine-base"`
    - `"music-mine-layer1": "music-mine-layer1"`
    - `"music-coal-base": "music-coal-base"`
    - `"music-coal-layer1": "music-coal-layer1"`
    - `"music-flooded-base": "music-flooded-base"`
    - `"music-flooded-layer1": "music-flooded-layer1"`
    - `"music-frozen-base": "music-frozen-base"`
    - `"music-frozen-layer1": "music-frozen-layer1"`
    - `"music-fungal-base": "music-fungal-base"`
    - `"music-fungal-layer1": "music-fungal-layer1"`
    - `"music-ember-base": "music-ember-base"`
    - `"music-ember-layer1": "music-ember-layer1"`
    - `"music-crystallab-base": "music-crystallab-base"`
    - `"music-crystallab-layer1": "music-crystallab-layer1"`
  - `"defaults"`: fallback entries for unknown biomes:
    - `"musicBase": "music-surface-base"`
    - `"musicLayer1": "music-surface-layer1"`

## Acceptance

- Manifest validates as JSON
- `AudioEngine.loadManifest` parses all 16 keys without error
- Fallback keys present for graceful degradation

## Non-Goals

- Engine code changes (handled in engine-dual)

## Result

Manifest already contained all 16 music stem entries and fallback defaults. JSON validates. AudioEngine.loadManifest parses all keys. All unit tests pass. No engine code changes required (deferred to engine-dual). Unverified: music stem playback integration with biome-specific ambient system (requires engine-dual).
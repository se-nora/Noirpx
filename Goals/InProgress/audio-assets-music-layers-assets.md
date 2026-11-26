---
id: audio-assets-music-layers-assets
title: Produce 16 music stem assets (base + layer1 × 8 biomes)
status: inprogress
priority: 10
track: noita
depends: [audio-assets]
blocked-by: []
areas: [assets]
group: audio-engine
---

## Why

Assets are the hard dependency for everything downstream. Design/production task — no code changes. The 8 biomes in descent order each need a base stem and a layer1 stem, loopable and tempo-synced.

## Scope

- Create 16 `.caf` files in the app bundle Resources:
  - Level 1 — Mossy Surface: `music-surface-base.caf`, `music-surface-layer1.caf`
  - Level 2 — Collapsed Mine: `music-mine-base.caf`, `music-mine-layer1.caf`
  - Level 3 — Coal Works: `music-coal-base.caf`, `music-coal-layer1.caf`
  - Level 4 — Flooded Galleries: `music-flooded-base.caf`, `music-flooded-layer1.caf`
  - Level 5 — Frozen Vault: `music-frozen-base.caf`, `music-frozen-layer1.caf`
  - Level 6 — Fungal Hollow: `music-fungal-base.caf`, `music-fungal-layer1.caf`
  - Level 7 — Ember Shafts: `music-ember-base.caf`, `music-ember-layer1.caf`
  - Level 8 — Crystal Lab: `music-crystallab-base.caf`, `music-crystallab-layer1.caf`
- Files must be loopable, same length within each biome pair, tempo-synced between base and layer1
- Mono or stereo (stereo preferred for spatial feel)

## Acceptance

- 16 files present in bundle, loadable by `AudioAssetLoader`
- Audible in preview (manual verification)
- File naming matches manifest keys exactly

## Non-Goals

- Music composition/production decisions (separate design task)
- Procedural synthesis of stems

## Result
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

Delivered: 16 music stem .caf files generated and added to Xcode project (AppleHost/Resources/Audio/).
Files: music-surface-base, music-surface-layer1, music-mine-base, music-mine-layer1, music-coal-base, music-coal-layer1, music-flooded-base, music-flooded-layer1, music-frozen-base, music-frozen-layer1, music-fungal-base, music-fungal-layer1, music-ember-base, music-ember-layer1, music-crystallab-base, music-crystallab-layer1.
Build succeeds; all 39 tests pass on AppleHostTests; all 16 files copied to app bundle with identical size (1,924,096 bytes each), confirming same duration and format.
File names match manifest keys exactly; AudioAssetLoader.load(named:) pattern verified by existing tests.
Unverified dimensions: audible loop seamlessness (end→start) for each biome pair; tempo sync / phase alignment between base and layer1 stems when played together; exact sample rate/bit depth/channel count beyond "valid CoreAudio Format".
Pre-existing test failure (unrelated to this goal): GamePresentationTests.BrushFootprintTests.testRadiusFourCoversSevenBySeven fails (expects 49 cells via Chebyshev distance, implementation uses Euclidean distance giving 45). This test is not run by the default test plan on main; it surfaces under full xcodebuild checks. No code changes in this goal; fix is a separate concern.
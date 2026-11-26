---
id: audio-assets-material-pairs
title: Material-pair impact sound assets + manifest
status: planning
priority: 24
track: noita
depends: [audio-assets]
blocked-by: []
areas: [audio, assets]
group: audio-engine
---

## Why

Material interactions (water on rock, fire on oil, acid on sand, etc.) need distinct sounds. The current `audio-assets` has a single `material-contact.caf`. This goal adds per-pair assets and a manifest-driven lookup with generic fallback.

## Scope

- **Assets** (new `.caf` files in app bundle, added via Xcode Resources):
  - 17 materials → 289 ordered pairs; ship ~30 key pairs initially (water+rock, fire+oil, acid+sand, lava+water, blood+rock, slime+rock, steam+rock, gunpowder+fire, magicLiquid+rock, oil+fire, pitch+fire, ice+fire, gold+rock, sanctuaryWall+any, etc.)
  - Naming: `impact-<materialA>-<materialB>.caf` (alphabetical: `impact-fire-oil.caf`, `impact-rock-water.caf`)
  - Fallback: `impact-<material>.caf` (e.g., `impact-water.caf` for any water contact); ultimate fallback: `material-contact.caf`
- **AudioManifest.json** (bundle resource):
  - Add `"impact-<materialA>-<materialB>": "impact-<materialA>-<materialB>"` entries
  - Add `"impact-<material>": "impact-<material>"` fallback entries
- **AudioEngine** (`Sources/AppleHost/AudioEngine.swift`):
  - In `buffer(for:event:soundID:)` for `.materialContact`: look up `impact-${materialA}-${materialB}` → `impact-${material}` → `materialContact` (existing)
  - `materialA` = event.material (primary); `materialB` = secondary material from world query (if available) or primary
- **AudioRouter.SoundID**: no change (still `.materialContact`)
- **Tests** (`AppleHostTests/AudioAssetMaterialPairTests.swift`):
  - Manifest contains expected keys for shipped pairs
  - `AudioEngine.buffer(for:)` returns correct buffer for known pair, fallback, and ultimate fallback
  - Missing pair logs warning but returns fallback (no crash)

Out of scope: Creating the actual sound files (design task), creature vocal assets, music layer assets.

## Acceptance

- 30+ `impact-*.caf` files in bundle, loadable by `AudioAssetLoader`
- `AudioManifest.json` has entries for all shipped pairs + fallbacks
- `AudioEngine.play(.materialContact(material: .water, ...))` on rock → plays `impact-rock-water.caf` (or `impact-water.caf` if pair missing)
- Fallback chain works: unknown pair → material fallback → `material-contact.caf`
- All existing audio tests pass
- `swift test --parallel -c release` green

## Non-Goals

- Procedural synthesis of impact sounds
- Per-intensity asset variants (intensity scales volume only)
- 289 full pair matrix (start with ~30 key pairs; expand as needed)

## Result
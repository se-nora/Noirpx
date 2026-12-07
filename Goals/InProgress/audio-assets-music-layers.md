---
id: audio-assets-music-layers
title: Music stem assets + crossfade support
status: inprogress
priority: 20
complexity: 2
track: noita
depends: [audio-assets, audio-assets-music-layers-assets, audio-assets-music-layers-manifest, audio-assets-music-layers-engine-dual, audio-assets-music-layers-engine-crossfade, audio-assets-music-layers-tests]
blocked-by: []
areas: [audio, assets]
group: audio-engine
---

## Why

The current engine plays a single ambient bed per biome. For ducking and crossfade, we need at least 2 music layers (e.g., base + melody, or calm + intense) that can be mixed independently and crossfaded on biome transition.

This parent goal tracks the full feature. It is split into 5 sub-goals for incremental delivery:

1. **audio-assets-music-layers-assets** — Produce 16 music stem assets (base + layer1 × 8 biomes)
2. **audio-assets-music-layers-manifest** — Add AudioManifest.json with music stem entries
3. **audio-assets-music-layers-engine-dual** — AudioEngine dual-layer player infrastructure (simultaneous playback, independent gains)
4. **audio-assets-music-layers-engine-crossfade** — 2 s equal-power crossfade on biome transition
5. **audio-assets-music-layers-tests** — Dual-layer, crossfade, ducking, determinism tests

Each sub-goal is independently mergeable and testable. The first vertical slice (assets + manifest + dual-layer engine) delivers value without crossfade.

## Scope

- **Assets** (new `.caf` files in app bundle):
  - Min 2 stems per biome: `music-<biome>-base.caf`, `music-<biome>-layer1.caf` (loopable, same length, tempo-synced)
  - Example: `music-surface-base.caf`, `music-surface-layer1.caf`, `music-mine-base.caf`, `music-mine-layer1.caf`, etc.
  - Stems are mono or stereo; mixed on `musicMixer`
- **AudioManifest.json**:
  - `"music-<biome>-base": "music-<biome>-base"`
  - `"music-<biome>-layer1": "music-<biome>-layer1"`
- **AudioEngine** (`Sources/AppleHost/AudioEngine.swift`):
  - Two `AVAudioPlayerNode` per biome on `musicMixer` (base + layer1)
  - `playMusic(biome: String, layer: Int)` starts/stops layers with crossfade
  - Crossfade: 2 s equal-power crossfade (base gain 1→0, layer1 gain 0→1) on biome transition
  - Ducking (from `audio-mixer-5bus-stealing`): applies to `musicMixer` gain (affects all layers equally)
- **AudioRouter**: no change (music bus volume controls all layers)
- **Tests** (`AppleHostTests/AudioEngineMusicLayersTests.swift`):
  - Two layers play simultaneously at correct gains
  - Crossfade: base gain 1→0, layer1 gain 0→1 over 2 s (verify at 0.5 s intervals)
  - Ducking reduces both layers proportionally
  - Deterministic: same biome sequence → same crossfade curve

Out of scope: Adaptive music (horizontal re-sequencing), >2 layers, per-layer ducking, music composition.

## Acceptance

- 2 stems per biome (min 4 biomes = 8 assets) in bundle, loadable
- `AudioEngine` plays base + layer1 simultaneously; gains independent
- Crossfade test: biome transition triggers 2 s equal-power crossfade (gain sum ≈ 1.0 throughout)
- Ducking test: SFX burst → musicMixer gain drops to 0.2 → both layers attenuated
- Deterministic mode: identical biome sequence → identical mixed buffer
- All existing audio tests pass

## Non-Goals

- Adaptive music engine (horizontal/vertical)
- >2 layers per biome
- Per-layer volume/ducking controls
- Music composition/production

## Result
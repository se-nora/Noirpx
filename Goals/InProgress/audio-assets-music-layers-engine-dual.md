---
id: audio-assets-music-layers-engine-dual
title: AudioEngine dual-layer player infrastructure
status: inprogress
priority: 20
track: noita
depends: [audio-assets-music-layers-manifest]
blocked-by: []
areas: [audio]
group: audio-engine
---

## Why

Core playback capability — two independent layers per biome on `musicMixer`. This is the first vertical slice that delivers value: music plays with two mixable layers, ducking works on the mixer, and the asset pipeline is exercised.

## Scope

Changes to `Sources/AppleHost/AudioEngine.swift`:

- Replace single `ambientBed` player with two player-node caches keyed by `(biome, layer)` where `layer ∈ {0, 1}` (0 = base, 1 = layer1)
- Add `musicBuffers: [String: [Int: AVAudioPCMBuffer]]` cache (biome → layer → buffer) protected by `cacheLock`
- In `buffer(for:event:soundID:)` for `.ambientBed`:
  - Load `music-<biome>-base` and `music-<biome>-layer1` into `musicBuffers[biome][0]` and `[1]`
  - Use `manifestDefaults["musicBase"]` and `["musicLayer1"]` as fallbacks
- In `drainPending()` / `schedule()` for `ambientBed`:
  - Start **both** layers looping at initial gains (base=1.0, layer1=0.0)
  - Per-player `volume = effectiveMusicVolume * layerGain` where `layerGain` is initially 1.0 for base, 0.0 for layer1
  - Both players connected to `musicMixer` (existing)
- Ducking via `musicMixer.outputVolume` already works — no change needed
- Compatible with future 5-bus hierarchy (`audio-mixer-5bus-stealing`): `musicMixer` remains the music bus

## Acceptance

- `play(.ambientBed(biome: "Mossy Surface", tick: 1))` → both layers audible, base at full gain, layer1 silent (gain 0)
- `musicVolume` change attenuates both layers proportionally
- Existing SFX/ambient tests still pass
- No crashes or audio glitches when switching biomes (though crossfade not yet implemented)

## Non-Goals

- Crossfade logic (separate sub-goal)
- Per-layer ducking controls
- Adaptive music

## Result

Merged dual-layer music playback infrastructure (commit 18c5535 + merge a93874b for stereo format fix). AudioEngine.swift now maintains two player-node caches per biome (base + layer1) on musicMixer with `musicBuffers` cache for both layers. Ducking via `musicMixer.outputVolume` works automatically. All 15 AudioEngineTests pass (7 original + 3 new .skipped mode + 5 new .real mode). Build succeeds.

**Unverified dimensions:**
- Real-device audio quality and latency not measured (simulator only)
- Crossfade on biome switch not implemented (per non-goals)
- Adaptive music hooks not added (per non-goals)
- iOS background/foreground interruption behavior tested only via handler invocation, not real interruptions
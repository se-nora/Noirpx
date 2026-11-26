---
id: audio-mixer-5bus-stealing
title: Audio mixer — 5-bus hierarchy, priority voice stealing, ducking
status: planning
priority: 26
track: noita
depends: [audio-host-engine, audio-deterministic-scheduler]
blocked-by: []
areas: [audio, host]
group: audio-engine
---

## Why

The current engine has 2 buses (SFX, music) with no voice stealing and simple volume ducking. Particle-heavy scenes can exceed voice limits, causing abrupt cutoffs. A 5-bus hierarchy with priority-based stealing and smooth ducking curves handles this deterministically.

## Scope

- **AudioRouter** (`Sources/AppleHost/AudioRouter.swift`):
  - Add `SoundID.priority: UInt8` (explosionHigh=255, explosionMedium=200, explosionLow=150, spellCast=180, creatureDeath=160, creatureHurt=140, materialContact=100, ambientBed=50)
  - Add bus volumes: `ambientVolume`, `voiceVolume` (persisted, defaults 1.0)
  - `effectiveVolume(for:)` uses bus-specific volume: SFX→sfxVolume, ambient→ambientVolume, music→musicVolume, voice→voiceVolume
- **AudioEngine** (`Sources/AppleHost/AudioEngine.swift`):
  - 5 mixer nodes: `masterMixer → { sfxMixer, ambientMixer, musicMixer, voiceMixer }`
  - Voice pool: 128 `AVAudioPlayerNode` shared; each bus has cap (SFX: 64, ambient: 8, music: 4, voice: 16)
  - `SoundID.bus: Bus` mapping: explosions/spell/material/creature → SFX; ambientBed → music; future voice lines → voice
  - Priority stealing: on voice exhaustion, find lowest-priority playing voice across all buses; fade out over 10 ms (volume ramp), then reclaim
  - Ducking (per-bus, triggered by SFX activity):
    - SFX active → music gain 0.2 (50 ms attack), ambient gain 0.5 (100 ms), voice gain 0.7 (200 ms)
    - SFX inactive 500 ms → music/ambient/voice recover (music 1 s, ambient 2 s, voice 500 ms)
    - Implemented via per-bus `targetGain` + exponential smoothing on audio queue
- **Deterministic mode**: voice stealing order must be deterministic (priority → voiceIndex); ducking gains computed deterministically from event sequence
- **Tests** (`AppleHostTests/AudioEngineMixerTests.swift`):
  - Voice stealing: 200 events with mixed priorities → only highest-priority voices play; stolen voices fade cleanly
  - Ducking: SFX burst → music gain ≤ 0.25 within 100 ms; release → music gain ≥ 0.95 within 1.5 s
  - Deterministic: identical event sequence → identical voice allocation + ducking gains

Out of scope: Adaptive music layering, per-voice DSP, spatial bus panning, music crossfade (handled by `audio-assets-music-layers` + `audio-ambient`).

## Acceptance

- 5 mixer nodes connected correctly; bus volumes persist via `AudioRouter`
- Voice stealing test: 200 events → no crashes, stolen voices fade (no clicks), priority order respected
- Ducking test: music/ambient/voice gains follow curves within tolerance
- Deterministic mode: identical sequence → identical voice indices + ducking gains (captured via sink)
- Performance: 128 voices + ducking < 0.5 ms/tick on M3 (Release)
- All existing audio tests pass

## Non-Goals

- Adaptive music (horizontal/vertical)
- Per-voice filters, distortion, EQ
- More than 5 buses
- Crossfade between music beds (separate goal)

## Result
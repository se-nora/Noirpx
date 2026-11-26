---
id: audio-engine-bus-priority
title: Audio engine — bus hierarchy, voice stealing, dynamic ducking
status: planning
priority: 20
track: noita
depends: [audio-engine-foundation-core]
blocked-by: []
areas: [audio, platform]
group: audio-engine
---

## Why

The core foundation uses a fixed 64-voice pool with round-robin assignment and simple two-bus ducking. Particle-heavy spells, explosions, and creature swarms can spawn 50+ simultaneous sources, causing voice starvation and abrupt cutoffs. A priority-based voice stealing system with a multi-bus hierarchy (master → SFX/ambient/music/voice → per-category) and smooth ducking curves solves this.

## Scope

- **Bus hierarchy**: `masterMixer → { sfxMixer, ambientMixer, musicMixer, voiceMixer }`; each sub-mixer has independent volume (persisted via `AudioRouter`)
- **Voice pool**: 128 voices total, allocated per-bus with caps (e.g. SFX: 64, ambient: 8, music: 4, voice: 16)
- **Priority stealing**: Each `SoundID` has a `priority: UInt8` (explosionHigh=255, spellCast=200, creatureDeath=180, materialContact=100, ambientBed=10). On pool exhaustion, steal lowest-priority playing voice (fade out over 10 ms, then reclaim)
- **Dynamic ducking**: Per-bus ducking curves. SFX activity → duck music to 0.2 (50 ms attack) / ambient to 0.5 (100 ms). Voice activity → duck music to 0.1, ambient to 0.3, SFX to 0.7 (200 ms). Release times: music 1 s, ambient 2 s, SFX 500 ms.
- **Music layer crossfade**: `AudioEngine` supports two simultaneous music beds (current/next) with crossfade on biome transition (driven by `audio-ambient` goal)

## Acceptance

- Voice stealing test: 200 simultaneous events with varied priorities → only highest-priority voices audible; stolen voices fade cleanly (no clicks)
- Ducking test: SFX burst → music ducks to 0.2 within 50 ms; release → music recovers to 1.0 within 1 s
- Crossfade test: two ambient beds → 2 s crossfade with constant perceived loudness
- Deterministic: identical event sequence + priorities → identical voice allocation (stealing order deterministic by priority then voice index)
- Performance: 128 voices + ducking curves < 0.5 ms/tick on M3 (Release)

## Non-Goals

- Adaptive music (horizontal re-sequencing, vertical layering)
- Per-voice DSP (filters, distortion)
- Spatial bus panning (bus is mono/stereo mix only)

## Result
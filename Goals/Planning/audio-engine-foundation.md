---
id: audio-engine-foundation
title: Audio engine foundation
status: planning
priority: 38
track: noita
depends: []
blocked-by: []
areas: [audio, platform]
group: ""
---

## Why

PLAN.md pillar 2 lists "audio engine (stub only)" as missing. There is an `audio-spatial-fix-listener-lock` goal for a specific bug but no foundational audio engine. A proper engine handles: spatial 3D audio (position, velocity, occlusion), dynamic mixing (priority, ducking), deterministic playback for replay, and platform abstraction (AVAudioEngine on Apple). The simulation publishes audio events; the engine schedules and renders them.

## Scope

- `AudioEvent` published by simulation: type (impact, explosion, spell, creature, ambient, music sting), position, velocity, intensity, material pair
- Spatial engine: 3D panning, distance attenuation, Doppler, occlusion by material grid (raycast to listener)
- Mixer: bus hierarchy (master, SFX, ambient, music, voice), priority-based voice stealing, ducking (music under SFX)
- Deterministic scheduler: same event sequence = bit-identical audio buffer (for replay verification)
- Platform adapter: AVAudioEngine on macOS/iOS; headless null sink for tests
- Asset system: sound banks (impact by material pair, creature vocals, spell casts, ambient loops, music layers)
- Listener: follows camera with smoothing; velocity for Doppler

Out of scope: specific sound assets, music composition, adaptive music system, HRTF/binaural, audio settings UI.

## Acceptance

- Simulation publishes `AudioEvent` each tick; engine consumes without mutating simulation
- Spatial audio: position, distance, occlusion by solids affect loudness/panning correctly
- Mixer handles 64+ concurrent voices with priority stealing and ducking
- Deterministic: identical event sequence produces identical output buffer (headless test)
- Platform adapter works on macOS and iOS; headless test passes
- 60 FPS audio budget met on target devices
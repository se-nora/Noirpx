---
id: audio-mixer-5bus-stealing
title: Audio mixer — 5-bus hierarchy, priority voice stealing, ducking
status: todo
priority: 26
complexity: 2
track: noita
depends: [audio-bus-model, audio-voice-pool-stealing, audio-bus-ducking]
blocked-by: []
areas: [audio, host]
group: audio-engine
---

## Why

The current engine has 2 buses (SFX, music) with no voice stealing and simple volume ducking. Particle-heavy scenes can exceed voice limits, causing abrupt cutoffs. A 5-bus hierarchy with priority-based stealing and smooth ducking curves handles this deterministically.

This parent goal indexes three vertical slices that together deliver the full mixer:

1. **audio-bus-model** — 5-bus graph, per-bus volumes, bus/priority mapping, trace sink
2. **audio-voice-pool-stealing** — 128-voice shared pool with priority stealing (10 ms fade)
3. **audio-bus-ducking** — SFX-triggered ducking on music/ambient/voice with exponential smoothing

Splitting isolates the router contract and graph wiring (pure, testable without hardware) from the playback-layer redesign and the ducking curves. Each child merges independently and unblocks the next.

## Scope

**Split deliveries** (see child goals for details):

- `audio-bus-model`: `AudioRouter` gains `SoundID.bus`, `SoundID.priority`, `ambientVolume`/`voiceVolume` (persisted), `effectiveVolume` per bus; `AudioEngine` builds `masterMixer → {sfxMixer, ambientMixer, musicMixer, voiceMixer}`; adds `mixerSink` trace; tick counter per drain batch. No behavior change to existing 8 `SoundID` cases.
- `audio-voice-pool-stealing`: Shared pool of 128 `AVAudioPlayerNode`; per-bus caps (SFX 64, ambient 8, music 4, voice 16); steal lowest (priority → voiceIndex) within bus, then globally; 10 ms fade recorded in pure allocator, hard stop in `.real`; `.skipped` mirrors allocation logic and records `voiceIndex` in trace. Tests in `AppleHostTests/AudioEngineMixerTests.swift`.
- `audio-bus-ducking`: Per-bus `targetGain` driven by SFX activity, advanced by tick counter (1/60 s): music 0.2 (50 ms attack), ambient 0.5 (100 ms), voice 0.7 (200 ms); recover after 500 ms silence (music 1 s, ambient 2 s, voice 500 ms). `.real` applies via mixer `outputVolume` ramps on `audioQueue`; `.skipped` records `duckGain` per trace.

**Cross-cutting:**
- `ambientBed` stays on the music bus (dual-layer biome beds = music); `ambientMixer` bus exists with its own cap 8 and `ambientVolume`, reserved for future ambient one-shots (weather/cave drones). `voiceMixer` bus exists with cap 16 and `voiceVolume`, reserved for future voice lines. Zero current `SoundID` routes to ambient or voice.
- Determinism for stealing/ducking is verified via the extended `mixerSink` trace (no bit-identical buffer rendering needed; that remains `audio-deterministic-scheduler`).
- Fade on steal: 10 ms linear envelope in pure allocator; `.real` accepts hard stop (clicks documented as unverified). A follow-up can add per-voice mixer nodes or envelope engine.
- Bus caps sum to 92 < 128; 36 slots are uncapped reserve for overflow.

## Acceptance

All three children merged, tests green, no crashes in Release:
- Voice stealing verified via `mixerSink` (stolen voices don't reappear, priority order respected)
- Ducking gains follow curves within tolerance via `mixerSink`
- Deterministic: identical event sequence → identical voice indices + ducking gains via trace
- All existing audio tests pass; `swift test --parallel -c release` green

## Non-Goals

- Adaptive music (horizontal/vertical)
- Per-voice filters, distortion, EQ
- More than 5 buses
- Crossfade between music beds (separate goals)
- Bit-identical buffer rendering (stays with `audio-deterministic-scheduler`)
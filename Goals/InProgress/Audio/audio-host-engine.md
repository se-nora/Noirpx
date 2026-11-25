---
id: audio-host-engine
title: AVAudioEngine playback implementation in AppleHost
status: inprogress
priority: 24
track: noita
depends: [audio-core]
blocked-by: []
areas: [audio, host]
group: audio
---

## Why

The simulation core defines the `AudioEvent` contract. The Apple host needs to
actually play sounds using AVAudioEngine. This is the first host-side audio
goal; it provides the engine, node graph, and per-event playback without
requiring asset bundles yet (can use system sounds or synthetic tones for
verification).

## Scope

Add to `AppleHost/`:
- `AudioEngine.swift` — `final class AudioEngine: AudioPlayback, ObservableObject`:
  - Owns `AVAudioEngine`, `AVAudioMixerNode` for SFX, `AVAudioMixerNode` for music
  - `play(_ event: AudioEvent)` implementation: routes to appropriate buffer/player
  - Master/SFX/Music volume properties (`@Published`, 0.0–1.0), persisted to `UserDefaults`
  - `mute` boolean, persisted
  - Lifecycle: start/stop engine, handle interruption, background/foreground
  - Thread-safe: all calls from simulation tick are `play()` which posts to audio thread
- Wire into `GameModel`:
  - `private var audioEngine = AudioEngine()`
  - Pass to `caveRun.simulation.audioPlayback = audioEngine` on run start
  - Observe `audioEngine.masterVolume`, `sfxVolume`, `musicVolume` for HUD
- No asset loading yet — use `AVAudioTonePlayer` or generate silent buffers for
  compile verification; real assets in `audio-assets`

## Acceptance

- `AudioEngine` compiles and links AVAudioEngine (no missing symbols)
- `GameModel` instantiates `AudioEngine` and injects it into `Simulation` on every run start
- `AudioEngine.play(_:)` returns in < 1 ms (non-blocking) when called from simulation tick
- Volume changes take effect immediately on next `play()`
- Mute silences all output
- Engine handles app interruption (phone call, background) without crash; resumes on foreground
- Test: `AudioEngineTests` mocks `AudioEvent` and verifies `play()` is called; no audio hardware needed

## Non-Goals

- Sound asset bundle (see `audio-assets`)
- Spatial panning/distance attenuation (see `audio-spatial`)
- Per-biome ambient loop (see `audio-ambient`)
- Settings UI (see `audio-settings`)

## Result
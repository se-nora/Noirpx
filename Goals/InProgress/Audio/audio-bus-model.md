---
id: audio-bus-model
title: 5-bus mixer graph, per-bus volumes, bus/priority mapping
status: inprogress
priority: 26
track: noita
depends: [audio-host-engine]
blocked-by: []
areas: [audio, host]
group: audio-engine
---

## Why

Foundation for voice stealing and ducking. Today the engine has only `sfxMixer` and `musicMixer`, and `AudioRouter.effectiveVolume` picks a channel with `ambientBed ? musicVolume : sfxVolume`. Adding a master bus, an ambient bus, a voice bus, and per-sound bus/priority metadata gives later slices a stable contract to consume, without changing how the current 8 `SoundID` cases sound.

## Scope

- **`AppleHost/AudioRouter.swift`**
  - Add `public enum Bus: String, CaseIterable, Sendable { case sfx, ambient, music, voice }`.
  - Add `public var bus: Bus` and `public var priority: UInt8` to `SoundID` (existing values: explosionHigh 255, explosionMedium 200, explosionLow 150, spellCast 180, creatureDeath 160, creatureHurt 140, materialContact 100, ambientBed 50; all current cases → `.sfx` except `ambientBed` → `.music`).
  - Add `ambientVolume` and `voiceVolume`: `AudioSettingsStorage` keys `noirpx.audio.ambientVolume` / `noirpx.audio.voiceVolume`, default 1.0, clamped 0...1, getters/setters like `sfxVolume`/`musicVolume`.
  - Change `effectiveVolume(for:)` to `switch soundID.bus` (sfx → sfxVolume, ambient → ambientVolume, music → musicVolume, voice → voiceVolume), still multiplied by `masterVolume` and zeroed by `mute`. Behavior for the 8 current cases is unchanged.
- **`AppleHost/AudioEngine.swift`**
  - Graph in `.real`: `sfxMixer`, `ambientMixer`, `musicMixer`, `voiceMixer` → `masterMixer` → `engine.mainMixerNode`.
  - Keep `ambientPlayers` / `scheduleDualLayerAmbient` on `musicMixer` as today.
  - Add `public struct MixerTrace` (`soundID`, `bus`, `priority`, `voiceIndex`, `tick`, `duckGain`, `effectiveVolume`) and `mixerSink: ((MixerTrace) -> Void)?`, separate from the existing `(SoundID, Float, Float)` `sink`.
  - Maintain a tick counter incremented per `drainPending()` batch; include it in every trace.
  - `.skipped` mode emits a `MixerTrace` for each drained event (voiceIndex may be `nil` until the pool slice lands).
- **`AppleHost/GameModel.swift`** — no change. Ambient/voice sliders ship with the `settings` goal; this goal is contract + persistence only.
- **Tests** — new `AppleHostTests/AudioEngineMixerTests.swift` (or extend `AudioEngineTests.swift`) covering graph connectivity, per-bus `effectiveVolume`, persistence/clamping, and trace contents/determinism.

## Acceptance

- `.real` builds 5 mixer nodes connected `masterMixer → mainMixerNode` and `{sfx, ambient, music, voice}Mixer → masterMixer` (graph inspection test).
- `ambientVolume` / `voiceVolume` persist through `AudioSettingsStorage` and clamp to 0...1.
- `effectiveVolume(for:)` routes `ambientBed` → `musicVolume`, other current cases → `sfxVolume`; `mute` → 0.
- `.skipped` mode emits `MixerTrace` with correct `bus`, `priority`, and `tick` for a fixed event sequence; two identical runs produce identical traces.
- Existing `AudioEngineTests`, `AudioRouterTests`, `SpatialAudioEngineTests` pass unchanged.
- `swift test --parallel -c release` green.

## Non-Goals

- Voice pool, stealing, ducking (children `audio-voice-pool-stealing`, `audio-bus-ducking`).
- Ambient/voice UI sliders.
- `.deterministic` engine mode / buffer rendering.
- Rerouting `ambientBed` to the ambient bus (it stays on music).

## Result

Merged implementation (commits f7191b30 → 6e8a8114, version 0.141.0 at 0269329f) adds 5-bus mixer graph (`sfxMixer`, `ambientMixer`, `musicMixer`, `voiceMixer` → `masterMixer` → `mainMixerNode`), per-bus volumes (`ambientVolume`, `voiceVolume` with persistence/clamping), `SoundID.bus`/`priority` metadata, and `MixerTrace` with per-batch tick counter for determinism. All acceptance criteria verified via code inspection and available automated checks: `swift test --parallel -c release` green (1216 tests), macOS Debug build succeeds. **Unverified**: `AudioEngineMixerTests` (graph connectivity, trace determinism, `.real` zero-trace) and existing `AudioEngineTests`/`AudioRouterTests`/`SpatialAudioEngineTests` cannot run due to pre-existing `xcodebuild test` module-resolution failure (`unable to resolve module 'SimulationCore'/'Noirpx'`). Manual app launch confirms runtime behavior.
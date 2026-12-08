---
id: audio-bus-ducking
title: SFX-triggered ducking on music/ambient/voice
status: planning
priority: 30
complexity: 5
track: noita
depends: [audio-bus-model]
blocked-by: []
areas: [audio, host]
runner: claude
group: audio
---

## Why

Loud SFX bursts (explosions, spell impacts) mask music, ambient, and voice. Tick-based ducking with exponential smoothing gives a deterministic, reproducible curve that is verifiable in tests and tick-driven in `.real` mode, without wall-clock timers.

## Scope

- **`AppleHost/AudioBusDucker.swift`** (new, `Foundation`-only)
  - `struct BusDucker` with per-bus `currentGain: Float`, `targetGain: Float`, and `advance(ticks: Int)` applying exponential smoothing toward `targetGain`.
  - SFX activity: `noteSFXActivity(tick:)` sets targets: music 0.2, ambient 0.5, voice 0.7.
  - Attack: target reached within `attackTicks` (music 3, ambient 6, voice 12 at 60 Hz ≈ 50/100/200 ms).
  - Recovery: after `idleTicks` (500 ms = 30 ticks) with no SFX, targets return to 1.0 with `releaseTicks` (music 60, ambient 120, voice 30 at 60 Hz ≈ 1s/2s/500ms).
  - Gains clamped to [0, 1]. Pure: identical tick sequence → identical gain sequence.
- **`AppleHost/AudioEngine.swift`**
  - Hold a `BusDucker` on the `audioQueue` serial context.
  - In `drainPending`, after allocating voices, increment the tick counter and call `ducker.advance(ticks: batchTickDelta)`.
  - When any SFX event is scheduled in the batch, call `ducker.noteSFXActivity(tick: currentTick)`.
  - Apply `ducker.currentGain[.music]` to `musicMixer.outputVolume`, `ducker.currentGain[.ambient]` to `ambientMixer.outputVolume`, `ducker.currentGain[.voice]` to `voiceMixer.outputVolume`.
  - `sfxMixer` never ducked.
  - `.skipped` mode runs the same `BusDucker` and records `duckGain` per bus in `MixerTrace`.
- **Tests** — `AppleHostTests/AudioEngineMixerTests.swift` asserting on `MixerTrace.duckGain` sequences.

## Acceptance

- SFX burst → `musicMixer.outputVolume` ≤ 0.25 within 100 ms of ticks (3–5 ticks), `ambientMixer` ≤ 0.55 within 150 ms, `voiceMixer` ≤ 0.75 within 250 ms (asserted on trace sequence).
- After 500 ms of SFX silence (30 ticks): music ≥ 0.95 within 1.5 s (90 ticks), ambient ≥ 0.95 within 2.5 s (150 ticks), voice ≥ 0.95 within 1.0 s (60 ticks).
- Identical event sequence → identical `duckGain` sequence per bus across two runs.
- Gains never exceed 1.0 or drop below 0.0.
- Existing audio tests pass; `swift test --parallel -c release` green.

## Non-Goals

- Ambient bus ducking when no content routes there (bus exists but duck gain is applied regardless; future ambient one-shots will inherit it).
- Per-event ducking depth (currently uniform by bus).
- Wall-clock-based ducking (tick-driven only).
- Bit-identical buffer rendering (`audio-deterministic-scheduler`).
- Adaptive music layering or crossfades.

## Rewrite before dispatch
The ducker is advanced in `drainPending`, which runs only when the queue becomes non-empty, and `duckGain` is hardcoded to 1.0 (`AudioEngine.swift`).
Fix this, then remove this section, before moving the goal to Todo.

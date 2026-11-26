---
id: audio-engine-foundation-core
title: Audio engine foundation — core scheduler, mixer, listener, material banks
status: todo
priority: 37
track: noita
depends: []
blocked-by: []
areas: [audio, platform]
group: audio-engine
---

## Why

The `audio-core` (0.73.0) and `audio-spatial` (0.93.0) goals established the event enum, playback protocol, and basic pan/distance. The engine still lacks: a deterministic scheduler (same event sequence → same voice assignment/timing), a material-pair sound bank lookup (so water-on-rock differs from fire-on-oil), listener smoothing (to avoid pops on camera lerp), and a two-bus mixer with SFX ducking under music. This goal delivers the minimal coherent foundation so simulation can emit audio events with predictable, testable results.

## Scope

- **AudioEvent**: add `velocity: CellVelocity?` field to all positional cases (stored for future Doppler; not used yet)
- **AudioPlayback**: no change (protocol stable)
- **AudioEngine** (AppleHost):
  - Deterministic scheduler: on `play(_:)`, assign a voice index from a fixed pool (e.g. 64 voices) by `soundID` round-robin; record `(voiceIndex, soundID, volume, pan, tick)` in a ring buffer for replay verification
  - Two-bus mixer: keep `sfxMixer` and `musicMixer`; apply ducking — when any SFX voice starts, ramp `musicMixer.volume` to 0.3 over 50 ms; when no SFX voices playing for 500 ms, ramp back to 1.0
  - Listener smoothing: exponential smoothing on `listenerPosition` with configurable `smoothingHalfLife: TimeInterval = 0.1` (≈6 ticks at 60 Hz); updated on main thread, read on tick thread under `listenerLock`
  - Bounded pending buffer (existing 256 cap) and test sink unchanged
- **AudioRouter**: add `materialPairBank: MaterialPairSoundBank` (injected at init); `soundID(for:)` consults bank for `.materialContact` events (fallback to `.materialContact` if pair not found)
- **MaterialPairSoundBank** (new type, AppleHost):
  - `struct MaterialPairKey: Hashable { let a: Material; let b: Material }` (ordered: primary, secondary)
  - `var mappings: [MaterialPairKey: SoundID]` — e.g. `.water + .rock → .waterSplash`, `.fire + .oil → .fireCrackle`
  - `func soundID(for material: Material, intensity: UInt8) -> SoundID` — generic fallback by material + intensity bucket
- **AudioAssetLoader**: no change (loads buffers for `SoundID` cases)
- **Tests**:
  - New `AudioEngineSchedulerTests`: identical event sequence → identical voice assignments, volumes, pans (headless sink)
  - New `MaterialPairSoundBankTests`: lookup correctness, fallback chain
  - New `AudioEngineListenerSmoothingTests`: smoothed position converges, no pops (verify pan trajectory)
  - New `AudioEngineDuckingTests`: music volume ramps down/up with SFX activity

Out of scope: Doppler (velocity unused), occlusion (raycast), priority voice stealing, multi-bus beyond SFX/music, adaptive music, HRTF, settings UI.

## Acceptance

- `AudioEngineSchedulerTests`: 1000-event sequence replay produces bit-identical `(voiceIndex, soundID, volume, pan)` capture in headless mode
- `MaterialPairSoundBankTests`: all 16×16 material pairs resolve to a `SoundID` (generic fallback for unmapped pairs)
- `AudioEngineListenerSmoothingTests`: listener at (0,0) → target (100,0); after 30 ticks pan reaches 0.95×targetPan; no single-tick pan jump > 0.1
- `AudioEngineDuckingTests`: play 10 SFX events over 200 ms → music volume ≤ 0.35 within 100 ms; stop SFX → music volume ≥ 0.95 within 600 ms
- All existing audio tests pass (no regression)
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug green

## Non-Goals

- Doppler pitch shift (velocity stored but not consumed)
- Material-grid occlusion raycast
- Priority-based voice stealing (fixed pool, round-robin is deterministic)
- More than two buses (SFX, music)
- Crossfade between ambient beds (handled by `audio-ambient`)

## Result
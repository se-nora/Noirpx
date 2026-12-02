---
id: audio-voice-pool-stealing
title: 128-voice pool with priority stealing
status: inprogress
priority: 27
track: noita
depends: [audio-bus-model]
blocked-by: []
areas: [audio, host]
group: audio-engine
---

## Why

Particle-heavy scenes currently reuse one `AVAudioPlayerNode` per `SoundID`, so repeated explosions queue instead of overlapping and there is no voice limit or priority policy. A shared 128-voice pool with priority stealing keeps the highest-value sounds audible under load and makes allocation order deterministic and testable.

## Scope

- **`AppleHost/AudioVoicePool.swift`** (new, `Foundation`-only, no `AVFoundation`)
  - `VoiceRequest { soundID, bus, priority, tick }`
  - `VoiceAllocation { voiceIndex, stolen: Bool, stolenIndex: Int?, fadeTicks: Int }`
  - `struct VoiceAllocator` with 128 fixed slots and per-bus caps (SFX 64, ambient 8, music 4, voice 16).
  - Allocation rule: if the bus has a free slot and a global node is free → allocate. If the bus is at cap → steal within the bus (lowest `priority`, then highest `voiceIndex`). If the global pool is exhausted → steal the globally lowest `(priority, voiceIndex)` then drop. Caps sum to 92, so 36 slots are uncapped overflow reserve.
  - Steal emits a 10 ms linear fade envelope (recorded as `fadeTicks` at 60 Hz = 1 tick) in the pure allocator. Identical request order → identical allocation sequence.
- **`AppleHost/AudioEngine.swift`**
  - Replace `players: [SoundID: AVAudioPlayerNode]` with a fixed indexed pool of 128 `AVAudioPlayerNode`, pre-attached to the bus mixer for their allocated bus. Keep `ambientPlayers` / `scheduleDualLayerAmbient` out of the pool (looping beds are not one-shots).
  - Rewrite the `.real` branch of `drainPending`/`schedule` to request a slot, set node volume/pan, schedule, and start. Apply bus and duck gains at the bus mixer, not on player nodes.
  - `.skipped` mode runs the same `VoiceAllocator` logic without touching nodes and records `voiceIndex` in `MixerTrace`.
  - `.real` accepts a hard stop on steal (no click-free promise); the fade envelope is verified numerically in the pure allocator.
- **Tests** — `AppleHostTests/AudioEngineMixerTests.swift` plus `AppleHostTests/VoiceAllocatorTests.swift` if the pure model is kept separate.

## Acceptance

- 200 mixed-priority events: only the highest-priority voices are retained, and the `voiceIndex` sequence recorded via `mixerSink` is identical across two runs.
- Steal picks the lowest `(priority, voiceIndex)` within the exhausted bus; per-bus caps (64/8/4/16) are respected; global exhaustion steals globally-lowest.
- Repeated same-`SoundID` events overlap (no serial queuing) in `.real`.
- No crash or hang under a 200-event burst.
- Existing audio tests pass; `swift test --parallel -c release` green.

## Non-Goals

- Click-free 10 ms ramps in `.real` (documented unverified; follow-up if needed).
- Ducking curves (child `audio-bus-ducking`).
- `.deterministic` engine mode / bit-identical buffer rendering.
- Adaptive music or per-voice DSP.
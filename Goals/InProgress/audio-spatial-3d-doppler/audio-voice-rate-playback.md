---
id: audio-voice-rate-playback
title: Play a pooled voice at a given pitch rate
status: inprogress
priority: 28
complexity: 5
track: noita
depends: [audio-voice-pool-stealing]
blocked-by: []
areas: [audio, host]
group: audio-spatial-3d-doppler
runner: claude
---

## Why

The engine can set volume and pan per voice but not pitch: every sound plays
at the rate it was recorded. Doppler (`audio-spatial-3d-doppler`) and creature
pitch variation (`audio-creature-vocal-pitch-variation`) both need one sound
played faster or slower. `AVAudioPlayerNode.rate` does not do this in the
engine's graph (it is a 3D mixing property that only acts when the node feeds
an `AVAudioEnvironmentNode`), so the engine needs a mechanism whose effect is
visible in the rendered samples.

## Scope

Mechanism: resample the event's buffer before scheduling it. Sound effects
are short one-shot buffers, the work happens on `audioQueue` (never on the
render thread), the result is a pure function of buffer and rate, and the
same function serves the deterministic renderer
(`audio-deterministic-doppler`). The alternative, one `AVAudioUnitVarispeed`
per pooled voice, adds 128 effect nodes and moves each player off its bus
mixer input, which is where the player's volume and pan take effect; it is
not used.

**`AppleHost/AudioRateResampler.swift`** (new):

- `enum AudioRateResampler` with
  `static func resample(_ buffer: AVAudioPCMBuffer, rate: Float) -> AVAudioPCMBuffer?`.
  - Output has the input's format and channel count and
    `max(1, Int((Double(frameLength) / Double(rate)).rounded(.down)))` frames.
  - Each output frame `i` reads the input at position `Double(i) * rate` with
    linear interpolation between the two neighbouring frames (the last frame
    is held at the end).
  - `rate` must be finite and within `[0.25, 4.0]`; anything else returns
    `nil`. A non-float or empty buffer returns `nil`.
  - Same buffer and rate give byte-identical output.

**`AppleHost/AudioEngine.swift`**:

- `schedule(_:allocation:volume:pan:buffer:)` gains `rate: Float`. A rate of
  exactly 1.0 schedules the original buffer with no copy. Any other rate
  schedules `AudioRateResampler.resample(buffer, rate:)`; a `nil` result is a
  programming error (`assertionFailure`) and the event is not played.
- Every caller passes 1.0 in this goal, so playback is unchanged. Looping
  music players are not routed through the resampler.

**Tests**: new `AppleHostTests/AudioRateResamplerTests.swift`.

**Non-goals**: choosing rates (Doppler math is `audio-doppler-mix3d`, creature
variation is `audio-creature-vocal-pitch-variation`), wiring
`PendingItem.rate` into the drain (parent goal `audio-spatial-3d-doppler`),
time stretching without pitch change, band-limited resampling filters,
caching resampled buffers, changing rate while a voice is playing.

## Acceptance

- A 1 second 440 Hz sine buffer at 44.1 kHz resampled at rate 2.0 has 22050
  frames and twice the zero crossings per frame of the input (within 2
  percent); at rate 0.5 it has 88200 frames and half the zero-crossing rate.
- Rate 1.25 on a linear ramp buffer gives the expected interpolated values
  (within 1e-5) at frames 0, 1, 2 and the last frame.
- A stereo buffer keeps its channels separate: a left-only input gives a
  right channel of zeros.
- Two calls with the same input give byte-identical output.
- Rates 0.0, -1.0, 5.0, `.nan` and `.infinity` return `nil`; an empty buffer
  returns `nil`.
- Resampling a 0.5 second buffer at rate 1.5 takes under 1 ms per call in a
  Release build (`measure` block; the number is local evidence, not iPhone
  evidence).
- With every caller passing 1.0, all existing audio tests pass unmodified and
  no resampled buffer is created (asserted through an internal counter).
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' test
  -only-testing:AppleHostTests/AudioRateResamplerTests
  -only-testing:AppleHostTests/AudioEngineTests
  -only-testing:AppleHostTests/AudioEngineMixerTests` passes, and
  `scripts/checks.sh <worktree> --full` passes.
- No showcase scenario: nothing visible or audible changes. Say so in
  `## Result`.

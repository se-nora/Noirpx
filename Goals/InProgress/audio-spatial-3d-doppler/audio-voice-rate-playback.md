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

## Result

`AppleHost/AudioRateResampler.swift` resamples a float32 buffer by linear
interpolation (rate 0.25 to 4.0, output in the input's format,
floor(frames / rate) frames, last frame held; `nil` for a bad rate or an empty
or non-float buffer). `AudioEngine` chooses each pooled voice's buffer through
`playbackBuffer(_:rate:)`: the same instance at exactly 1.0, a resampled copy
otherwise, with internal counters for tests.

Deviation from scope: `schedule` takes `rate` in place of `allocation` and
picks the buffer before allocating a voice, because a resample failure after
allocating a voice (possibly a stolen one) would release a player that is still
sounding. Every caller passes 1.0; `PendingItem.rate` is computed but not
applied until `audio-spatial-3d-doppler` wires it. Looping music players do not
go through the resampler.

Evidence: targeted macOS Debug `xcodebuild test` (AudioRateResamplerTests,
AudioEngineTests, AudioEngineMixerTests), 29 tests, 0 failures, 0 skipped; a
real drain with an item rate of 1.5 schedules at 1.0 and creates no resampled
buffer. Release `measure` block: 0.30 ms per call for a 0.5 s mono buffer at
rate 1.5 (local Mac, testability build). Debug measured about 0.12 ms; why
Release read higher was not investigated. Delivery runs `checks.sh --full`.

No showcase scenario: nothing visible or audible changes (every caller plays at
rate 1.0).

Unverified: audible pitch change (no caller uses a rate other than 1.0),
real-window macOS launch (headless title and cave-run captures only), iPhone
resample cost, burst and stereo resample timing.

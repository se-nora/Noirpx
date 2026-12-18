---
id: audio-deterministic-doppler
title: Deterministic audio — Doppler shift during deterministic mixing
status: inprogress
priority: 30
complexity: 6
track: noita
depends: [audio-deterministic-core, audio-spatial-3d-doppler]
blocked-by: []
areas: [audio, host, test]
runner: claude
group: audio
---

## Why

Once `audio-deterministic-core` provides the fixed-buffer deterministic renderer and `audio-spatial-3d-doppler` provides the `Mix3D` rate (pan, gain, dopplerShift), Doppler pitch shift must be applied during deterministic mixing so replay-verified buffers reflect spatial motion. This slice wires the Doppler rate into the deterministic mixer without touching the `.real` path.

## Scope

**Files to change:**

1. `Sources/AppleHost/AudioEngine.swift`:
   - In `.deterministic` mode `drainPending()`, read `SpatialAudio.mix3D` rate for each `PendingItem` and apply dopplerShift pitch shift during buffer mixing (resample/adjust playback rate per event)
   - Sink `dopplerShift` field now reflects actual shift applied (non-zero when listener/source relative velocity is non-zero)

2. `Sources/AppleHost/SpatialAudio.swift` (no new API — consumes `Mix3D.rate` / `dopplerShift` already produced by `audio-spatial-3d-doppler`)

3. `AppleHostTests/AudioEngineDeterministicDopplerTests.swift` — new test file:
   - Known relative velocity → dopplerShift ≠ 0 in deterministic buffer sink
   - Same position, no velocity → dopplerShift == 0
   - Bit-identical: identical velocity sequence → identical buffer; different velocity → different buffer
   - Mix with occlusion → dopplerShift and occlusionGain both present

**Dependency note:** `audio-spatial-3d-doppler` (Todo, priority 28) must be merged before this goal can merge. Both share `areas: [audio, host]` so they serialize on main anyway.

## Acceptance

- `SpatialAudio.mix3D` rate / dopplerShift read during deterministic mixing
- dopplerShift == 0 when no relative velocity; ≠ 0 when listener/source move toward/away
- Bit-identical output for identical event + velocity sequences
- dopplerShift reflected in sink capture `(soundID, volume, pan, tick, dopplerShift)`
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug green

## Non-Goals

- True 3D audio / AVAudioEnvironmentNode (documented non-goal in INTERFACES.md host-and-input)
- Real-time Doppler on `.real` path
- Frequency-dependent Doppler (fixed rate multiplier)
- Changing `audio-spatial-3d-doppler` API — consumes its existing `Mix3D`

## Result

Deterministic mixing now applies Doppler pitch shift. `AudioEngine.play()` in `.deterministic` mode computes pan, gain and rate with `SpatialAudio.mix3D` from the play-time listener position and velocity (no listener: the event's own cell, rate 1.0) and stores the rate in the pending item; the drain reports it to `deterministicSink` and `mixDeterministic` mixes the take resampled by that rate (`max(1, floor(frames/rate))` frames, times volume; a rate of exactly 1.0 mixes the unmodified take, so existing renders are byte-identical). Ambient bed and stop events report 1.0. The rate is fixed at play time, so drain batching cannot change it. `.real` and `.skipped` are untouched. Docs (`docs/interfaces/host-and-input.md`, `AudioRouter.swift` doc comment) describe the new behaviour. The goal text's "dopplerShift == 0" is read as the neutral multiplier 1.0.

Evidence: code review APPROVE (opus); hosted AppleHostTests 127 tests 0 failures (new `AudioEngineDeterministicDopplerTests`, 11 tests, plus 8 existing audio suites unedited); `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 with the warning gate passing; Release build and headless smoke of title and cave run (build/launch captures); QA PASS; PO ACCEPT.

No showcase scenario: this is a hardware-free deterministic test-render mode with no player-visible change, so no scenario can show it; scenario fingerprints are unchanged.

Unverified: how the shift sounds in `.real` playback or on a device (`.real` is covered only by the existing suites; no audible-quality claim is made); `--full` checks (run by `merge-goal.sh` at delivery); bit-identity across CPU architectures and toolchains (documented as same architecture and toolchain only). Older deterministic recordings differ from new renders only when an event or the listener has a nonzero velocity (by design, documented).

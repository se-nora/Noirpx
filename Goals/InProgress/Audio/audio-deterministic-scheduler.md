---
id: audio-deterministic-scheduler
title: Deterministic audio scheduler — bit-identical buffer rendering
status: inprogress
priority: 28
complexity: 2
track: noita
depends: [audio-deterministic-core, audio-deterministic-doppler, audio-deterministic-occlusion]
blocked-by: []
areas: [audio, host, test]
group: audio
---

## Why

Replay verification requires that identical event sequences produce identical audio output. The current `.skipped` mode captures `(soundID, volume, pan)` triples but the real engine uses `AVAudioEngine` with non-deterministic thread timing. A deterministic mode renders directly to a fixed `AVAudioPCMBuffer` at 44.1 kHz on the audio queue, enabling bit-identical comparison. This parent goal tracks three sequential slices: core deterministic rendering, Doppler shift, and occlusion gain.

## Scope

Parent umbrella goal. Sub-goals deliver:

- `audio-deterministic-core` — `.deterministic` EngineStartMode, fixed 44.1 kHz buffer, sample-accurate drain, `renderDeterministicBuffer()`, bit-identical tests. Depends only on `audio-host-engine` (merged).
- `audio-deterministic-doppler` — Doppler pitch shift applied during deterministic mixing, reading `SpatialAudio.mix3D` rate. Depends on `audio-deterministic-core` + `audio-spatial-3d-doppler`.
- `audio-deterministic-occlusion` — occlusion gain applied during deterministic mixing via `WorldProvider`. Depends on `audio-deterministic-core` + `audio-occlusion-interface`.

The simulation core defines the contract only; it never plays sound. The Apple host implements playback. Rendering, UI, and simulation never mutate audio state; audio consumes game state only.

## Acceptance

All sub-goals merged and passing their acceptance criteria:

- `AudioEngine(engineStartMode: .deterministic)` initializes without `AVAudioEngine.start()`
- `drainPending()` mixes into deterministic buffer at correct sample positions
- Bit-identical output for identical event sequences (memcmp = 0)
- Doppler and occlusion gain reflected in deterministic buffer amplitude
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug green

## Non-Goals

- Real-time `AVAudioEngine` path (`.real` mode unchanged)
- Bit-identical across Swift versions / architectures (documented non-goal)
- Real-time playback from deterministic buffer
- Variable sample rates (fixed 44.1 kHz)
- Stereo panning in buffer (mono + pan metadata is sufficient for verification)

## Result

Closure of the umbrella: no source change. Each acceptance bullet was checked on current `main` against its merged sub-goals (`Goals/Merged/Audio/0.256.0.audio-deterministic-core.md`, `0.342.0.audio-deterministic-occlusion.md`, `0.374.0.audio-deterministic-doppler.md`). The diff is this file only.

| Acceptance bullet | Evidence (all in `AppleHostTests/`, hosted xcodebuild run) |
| --- | --- |
| `.deterministic` initializes without `AVAudioEngine.start()` | `AudioEngineDeterministicTests`: `testDeterministicModeConstructsPlaysAndRendersWithoutRunningTheEngine` (engine never running; 44.1 kHz mono float32), `testRenderReturnsNilOutsideDeterministicMode` |
| `drainPending()` mixes at tick-derived sample positions | `testEventTenTicksAfterFirstStartsAtTenTimesDefaultSamplesPerTick` (frame 7350), the 800 samples-per-tick variant (frame 8000), `testBufferGrowthKeepsEarlierSamplesAndMixesTheLateEventInFull`, `testDrainBatchSizeDoesNotChangeTheBuffer`, `testMovingOneEventToAnotherTickChangesTheBuffer` |
| Bit-identical output, memcmp = 0 | `testSameThousandEventSequenceIsByteIdenticalAcrossEngines`, `testSameVelocitySequenceIsByteIdenticalAcrossEngines` (Doppler), `testBitIdenticalSameLayout` (occlusion); negative control `testDifferentLayoutDifferentBuffer` |
| Doppler and occlusion reflected in buffer amplitude | `testShiftedBufferIsResampledTakeTimesVolume`, `testOcclusionAndDopplerCombine` (samples = resampled take x 0.6 x 0.25), `testDeterministicSinkReceivesOccludedVolumeAtDrain`, `testProviderInstalledAfterPlayAttenuatesDrain` |
| `swift test` and macOS Debug `xcodebuild` green | `NOIRPX_WARNING_GATE=1 scripts/checks.sh <wt> --quick` exit 0 (unit tests 3600 passed, 47 skipped; swift-testing 65 passed; macOS Debug build-for-testing, iOS Simulator and package-release builds, warning gate PASS); `--full` runs at delivery in `merge-goal.sh` |

Hosted run: `xcodebuild ... test -only-testing:AppleHostTests/AudioEngineDeterministic{,Doppler,Occlusion}Tests` (macOS Debug) -> `** TEST SUCCEEDED **`, 33 executed (12 + 11 + 10), 0 failures. AppleHostTests are not Swift package tests, so `swift test` never runs them; the two commands prove different bullets.

No showcase scenario: docs-only closure with no player-visible behavior (deterministic test-render mode), so the exemption applies and no scenario fingerprint changed. No visual check: no app, rendering or UI source changed.

Unverified: the literal `swift test --parallel -c release` (the repo gate `scripts/checks.sh` ran instead); the Release hosted run (`--full`, left to `merge-goal.sh`); any physical device, audible quality, or `.real` playback; bit-identity across architectures or Swift toolchains (documented non-goal). No occlusion-only test asserts exact buffer sample amplitude (the combined Doppler plus occlusion test covers that mixing path); an optional follow-up. `audio-deterministic-ci` (hash-golden CI gate) stays a separate open goal, no work done on it here.

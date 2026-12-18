---
id: audio-mixer-5bus-stealing
title: Audio mixer — 5-bus hierarchy, priority voice stealing, ducking
status: inprogress
priority: 26
complexity: 2
track: noita
depends: [audio-bus-model, audio-voice-pool-stealing, audio-bus-ducking]
blocked-by: []
areas: [audio, host]
group: audio
---

## Why

The current engine has 2 buses (SFX, music) with no voice stealing and simple volume ducking. Particle-heavy scenes can exceed voice limits, causing abrupt cutoffs. A 5-bus hierarchy with priority-based stealing and smooth ducking curves handles this deterministically.

This parent goal indexes three vertical slices that together deliver the full mixer:

1. **audio-bus-model** — 5-bus graph, per-bus volumes, bus/priority mapping, trace sink
2. **audio-voice-pool-stealing** — 128-voice shared pool with priority stealing (a recorded one-step fade, not applied)
3. **audio-bus-ducking** — explosion-triggered ducking on music/ambient/voice in linear 1/60 s steps

Splitting isolates the router contract and graph wiring (pure, testable without hardware) from the playback-layer redesign and the ducking curves. Each child merges independently and unblocks the next.

## Scope

**Split deliveries** (see child goals for details):

- `audio-bus-model`: `AudioRouter` gains `SoundID.bus`, `SoundID.priority`, `ambientVolume`/`voiceVolume` (persisted), `effectiveVolume` per bus; `AudioEngine` builds `masterMixer → {sfxMixer, ambientMixer, musicMixer, voiceMixer}`; adds `mixerSink` trace; tick counter per drain batch. No behavior change to existing 8 `SoundID` cases.
- `audio-voice-pool-stealing`: Shared pool of 128 `AVAudioPlayerNode`; per-bus caps (SFX 64, ambient 8, music 4, voice 16); a bus at its cap steals its lowest-priority voice, the highest voiceIndex on a tie, when the request's priority is at least the victim's; otherwise the request is dropped. The global-exhaustion steal exists in the allocator but cannot trigger while every bus is capped (caps sum to 92 of 128). A steal records `fadeTicks = 1` (one 60 Hz step) on the allocation; nothing applies it. In `.real` the stealer's buffer is scheduled on the victim's player without interrupting it (see Result). `.skipped` mirrors allocation logic and records `voiceIndex` in trace. Tests in `AppleHostTests/AudioEngineMixerTests.swift`.
- `audio-bus-ducking`: `BusDucker` ducks the music, ambient and voice buses in linear integer steps of 1/60 s while an `explosionMedium` or `explosionHigh` that got a voice is at most 30 steps old (500 ms hold). Attack runs 3/6/12 steps to 0.2/0.5/0.7 (music/ambient/voice) and release runs 60/120/30 steps back to 1.0. No exponential smoothing. `.real` writes the bus mixers' `outputVolume` each step from the step ticker it shares with the music crossfade; `.skipped` records `duckGain` per trace, stepped only by `advanceBusDuckerForTesting`.

**Cross-cutting:**
- `ambientBed` stays on the music bus (dual-layer biome beds = music) in the router and its trace, but the bed player connects to `ambientMixer` (`AppleHost/AudioEngine.swift`, `engine.connect(bedPlayer, to: ambientMixer, ...)`), so the ambient duck gain attenuates the bed while its trace reports the music gain; `ambientMixer` bus exists with its own cap 8 and `ambientVolume`, reserved for future ambient one-shots (weather/cave drones). `voiceMixer` bus exists with cap 16 and `voiceVolume`, reserved for future voice lines. Zero current `SoundID` routes to ambient or voice.
- Determinism for stealing/ducking is verified via the extended `mixerSink` trace (no bit-identical buffer rendering needed; that remains `audio-deterministic-scheduler`).
- Steal fade: the allocator records `fadeTicks = 1`; no envelope runs, and `.real` does not stop the victim (unverified for clicks; follow-up).
- Bus caps sum to 92 < 128; slots are shared, not reserved per bus, so at most 92 voices are busy.

## Acceptance

All three children merged, tests green, no crashes in Release:
- Voice stealing verified via `mixerSink` (a stolen index is re-granted only to an equal-or-higher priority request; priority order respected)
- Ducking gains follow curves within tolerance via `mixerSink`
- Deterministic: identical event sequence → identical voice indices + ducking gains via trace
- All existing audio tests pass; `swift test --parallel -c release` green

## Non-Goals

- Adaptive music (horizontal/vertical)
- Per-voice filters, distortion, EQ
- More than 5 buses
- Crossfade between music beds (separate goals)
- Bit-identical buffer rendering (stays with `audio-deterministic-scheduler`)

## Result

Children delivered: `audio-bus-model` (0.141.1), `audio-voice-pool-stealing` (0.142.0), `audio-bus-ducking` (0.369.0). This closure adds tests and corrects this file only; no production source changed.

New tests in `AppleHostTests/AudioEngineMixerTests.swift` (`.skipped` mode):

- `testSkippedDrainStealsLowestPriorityThenHighestIndex`: 64 equal-priority contacts fill the sfx cap, then three louder sounds steal voices 63, 62, 61; no index at or above the cap; no steal demotes a holder; the explosion starts a duck.
- `testSkippedDrainDropsLowerPriorityAndStealsForHigherOrEqual`: lower-priority requests at a full cap are dropped, higher or equal ones steal (`[nil, 63, nil, 62, nil, 61]`).
- `testSkippedMixedPriorityRunIsIdenticalAcrossFreshEngines`: three 72-event batches with ducker steps between them; two fresh engines give equal traces (216), with the expected voice indices per batch and music duck gains 1.0, 7/15 and 1/3.

Evidence:

- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO test -only-testing:AppleHostTests/AudioEngineMixerTests -only-testing:AppleHostTests/VoiceAllocatorTests -only-testing:AppleHostTests/AudioBusDuckerTests -parallel-testing-enabled NO ...` -> `** TEST SUCCEEDED **`: AudioEngineMixerTests 20, VoiceAllocatorTests 20, AudioBusDuckerTests 15, 55 tests, 0 failures, first run.
- `swift test --parallel -c release` was not run in this pass; `merge-goal.sh` runs it at delivery. This pass ran `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` (xctest 3631 passed, 47 skipped; swift-testing 65 passed; warning gate PASS), plus the focused xcodebuild run of AudioEngineMixerTests, VoiceAllocatorTests and AudioBusDuckerTests (55 tests, 0 failures).

No showcase: tests and docs only.

Unverified and known gaps:

1. In `.real` a steal schedules the new buffer with `options: []` (`AudioEngine.schedule`), so it plays after the victim's buffer instead of replacing it, and the victim's completion handler then releases the slot the stealer holds. Found by reading, no test. Follow-up goal: `audio-voice-steal-interrupt` (Goals/Todo/Audio).
2. `fadeTicks` is applied nowhere; a click-free steal is not done.
3. `.skipped` releases every voice at batch end, so steals are tested only within one drain batch.
4. No `SoundID` routes to the ambient or voice bus, so their caps and curves have pure tests only.
5. The global-exhaustion steal is unreachable with the current caps (92 of 128).
6. `AppleHostTests` run under `xcodebuild`, not `swift test`.
7. Audible quality is unverified.
8. Release was built and launched muted to the title screen only (visual check PASS, build/launch/mixer-visual/title.png); no audio path was exercised in Release, and no `--sound` run or audible check was done.

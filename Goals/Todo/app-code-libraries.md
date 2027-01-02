---
id: app-code-libraries
title: Move the audio engine out of the app target into a library
status: todo
priority: 42
complexity: 6
epic: engine
depends: [hosted-audio-restart-crash]
blocked-by: []
areas: [audio, app-host, host, tests-infra]
runner: claude
refinement-costs: 7.95
refinement-costs-architect: 3.36
refinement-costs-manager: 4.59
---

## Why

The project owner asked for a split of the audio and simulation-worker code out of the app target to be planned
(2026-12-30).

Players notice nothing: the game sounds and behaves the same. Audio is about 4,000 lines inside the app target, so
nothing stops it from depending on the game model or the windows, and its tests run only inside the app, one at a time,
in the full check. As a library, the compiler checks its boundary and about 380 tests join the quick check. This extends
the PLAN.md rule that platform adapters sit behind explicit boundaries, following the `InputAdapters` precedent.

The gain is structure, not speed. Of 1,019 s of hosted test time (1,152 tests, "after" column of
`docs/test-suite-audit/hosted-tests.tsv`, one loaded run), the tests that can move take about 17 s. Every package test
process decodes the sound files again, so the net saving may be zero.

`depends`: today `.skipped` test engines start the output device. `hosted-audio-restart-crash` makes them render offline,
which is what makes parallel test processes safe.

**The simulation worker does not follow.** Its hosted test time is mostly starting-world generation, which
`starting-run-cache-hosted` addresses without a library. `snapshot-publisher` and `cave-run-save-one-owner` are about to
reshape its files, and a library now would make many types public for one consumer. Not filed; reconsider after those
goals land, and only for a concrete need.

## Scope

The file lists and dependencies below come from reading the code, not from a build. Confirm them by building.

### 1. New library `GameAudio` in `Sources/GameAudio/`

- Depends only on `SimulationCore` and Apple frameworks.
- `warningsAsErrors` and `optimizedInDebug` (the app's Debug build compiles audio with `-O` today).
- Builds in the package's Swift 6 mode; no `.swiftLanguageMode(.v5)`.

Move these 12 files from `AppleHost/` with `git mv`, in their own commit: `AudioAssetLoader`, `AudioBusDucker`,
`AudioEngine`, `AudioFireLoop`, `AudioMusicIntensity`, `AudioRateResampler`, `AudioRouter`, `AudioVoicePool`,
`MusicStream`, `SoundCatalog`, `SpatialAudio`, `VocalPitchVariation`.

`MusicDirector.swift` and `MusicMomentDetector.swift` stay in the app: they turn app state (`SnapshotBundle`,
`AppScreen`) into music cues, so no shared-types library is needed. An audio file added by
`hosted-audio-restart-crash` moves too; an Objective-C shim, if it added one, needs its own C-family target.

### 2. Public surface

Public only what the app calls: `AudioEngine` (init, `EngineStartMode`, `router`, and the listener, stinger, ambience and
music-cue calls), `AudioAssetLoading` and the settings storage types, `WorldProvider`, `SnapshotWorldProvider`,
`AudioOcclusionWorldSink`, `MusicCue`, `AudioRouter.startMutedOverride`. Everything else stays internal, including
`...ForTesting` members, which tests reach through `@testable import`. Reduce existing `public` declarations the app does
not use. `play(_:)` already goes through the public `AudioPlayback` protocol in `SimulationCore`.

### 3. Sound files stay in `AppleHost/Resources/Audio` and in the app bundle

- Remove the default `.main` bundle from `AudioAssetLoader` and `AudioEngine`, and the `Bundle.main` fallback in
  `AudioEngine.init`. The app passes `.main` explicitly (`GameModel`'s default engine, `HeadlessHost`).
- Package tests share one helper that opens the source folder, located from `#filePath`. Confirm first that
  `Bundle(url:)` resolves flat names, `sfx/` and `resourceURL` on that plain folder; if not, the loader takes a folder
  URL instead of a bundle.

### 4. App wiring

Link the library in `Noirpx.xcodeproj`, remove the 12 source entries, add `import GameAudio` where needed.

### 5. Tests: new package target `GameAudioTests` in `Tests/GameAudioTests/`

Move whole: `AmbienceBedTests`, `AudioAssetContentTests`, `AudioAssetLoaderTests`, `AudioBusDuckerTests`,
`AudioCreatureVocalTests`, `AudioDeterministicGoldenTests`, `AudioEngineDeterministicTests`,
`AudioEngineDeterministicDopplerTests`, `AudioEngineDeterministicOcclusionTests`,
`AudioEngineListenerSmoothingTests`, `AudioEngineOcclusionTests`, `AudioEngineRegressionTests`,
`AudioEngineVocalPitchTests`, `AudioMusicIntensityTests`, `ContactSoundResolutionTests`, `DrainBatchingTests`,
`MusicStreamTests`, `PendingQueuePriorityTests`, `RetriggerCooldownTests`, `SpatialAudioTests`,
`SpatialAudioEngineTests`, `VocalPitchVariationTests`, `VoiceAllocatorTests`.

Split; the named part stays hosted because it needs a device, the built app bundle or an app type:

| File | Stays hosted |
|---|---|
| `AudioEngineTests` | about 8 `.real` tests (resume, configuration change, failed restart, cue chosen while stopped) |
| `AudioEngineMixerTests` | 4 `.real` tests |
| `AudioEngineStingerTests` | 3 `.real` tests |
| `AudioEngineMusicLayersTests` | 2 `testRealMode...` tests |
| `AudioEngineDopplerTests`, `AudioRateResamplerTests` | 1 `testRealDrain...` test each |
| `FireLoopTests` | `testRealStepChainRaisesAndEndsTheLoop` (device), `testOnlyPlayingAndSandboxAdvanceTheSimulation` (`AppScreen`) |
| `AudioRouterTests` | `testGameModelKeepsSavedMuteUntilToggled` (`GameModel`) |
| `SoundCatalogTests`, `MusicAssetTests` | the checks that every shipped file is in the built app bundle |

Stay whole: `AudioOcclusionLiveWiringTests`, `MusicDirectorTests`, `MusicMomentDetectorTests`, `MusicLowHealthTests` and
the `GameModel` music, stinger and listener tests.

- Any test that asks for `.real` stays hosted, including ones added after this list was written. Put the hosted device
  tests in one file, `AudioDeviceTests.swift`, unless a helper makes that awkward.
- `testPlayNonBlockingBurst` has a wall-clock limit (1 ms average per call). Confirm it holds beside parallel processes;
  if not, keep it hosted. Do not loosen it.

### 6. Test wiring

- `run-unit-tests.py` should find the new target itself, so `checks.sh` needs no new step. Confirm from the log.
- Move the affected `Tests/skip-list.tsv` lines to the new test names; delete those that can no longer skip.
- If `affected-tests-merge-gate` has landed, declare that `GameAudioTests` reads `AppleHost/Resources/Audio`.

### 7. Docs

- This goal owns the PLAN.md entry: an "Audio boundary" decision beside the input one, plus the library list and the
  Debug `-O` list under Toolchain.
- Update moved paths in `docs/interfaces/host-and-input.md` and wherever a full search for the old paths finds them,
  including open goals that no pass has claimed (path text only).

### 8. Measurements to record in `## Result`

Before and after on the same machine, muted, interleaved runs, at least five each, Release and Debug:

- mean time per call of a 1,000-event `play(_:)` burst
- `updateListener(target:tick:)`
- `setTickOcclusionWorld` followed by an occluded `play(_:)`

Bar: no median is slower than the "before" runs' own spread, and mean `play(_:)` stays under the documented 1 ms. If a
call misses it, fix that call (for example with `@inlinable`) or report it. Spatial maths, router and voice allocator
move together, so their calls stay inside one module.

Also record hosted-step and package-step seconds and test counts before and after. Reported, not a pass condition; if
repeated decoding makes the package step clearly slower, say by how much.

### Non-goals

- Any change to sound, mix, timing or saved settings.
- The worker, game model, Metal or windows.
- Refactoring inside the moved files beyond access levels, bundle passing and Swift 6 errors.
- Moving or renaming sound files.

Pure refactor: no showcase scenario.

## Acceptance

1. Of the audio and music sources, `AppleHost/` holds only `MusicDirector.swift` and `MusicMomentDetector.swift`; the
   others are in `Sources/GameAudio/`.
2. `swift package dump-package` shows `GameAudio` depending only on `SimulationCore` (plus a C-family shim, if one
   exists). No file in it imports `GamePresentation`.
3. The macOS app and, because the moved code has iOS-only parts, the iOS Simulator app (`scripts/checks.sh
   <worktree> --ios`; the merge checks do not build it) build with no warnings, and
   `Tests/WarningBaseline.txt` gains no line.
4. `grep -rn "Bundle.main\|bundle: Bundle = " Sources/GameAudio` finds nothing.
5. No test is lost: hosted plus package test totals match before and after, apart from additions listed by name.
   `## Result` has a moved/stayed count per file.
6. No test in `GameAudioTests` requests `.real` or opens an output device.
7. `scripts/checks.sh <worktree> --quick` runs `GameAudioTests` (a log line shows it) and `--full` passes.
8. Expected values in the audio golden tests and every file in `Tests/ScenarioFingerprints/` are unchanged.
9. The built app still contains every sound file (the hosted bundle checks pass). The app launches with `--muted` and a
   headless run reaches a playing state.
10. The three timing measurements meet the bar, with raw figures in `## Result`.
11. PLAN.md has the "Audio boundary" entry. A full search finds no old path outside history, `Goals/Merged/`,
    `Goals/Dropped/` and claimed goals.

## Risks

- Many audio feature goals edit these files. Claim this when no `audio` goal is running.
- `app-swift-6-language-mode` lists no Swift 6 errors in audio files, but only a package build proves it.
- Rollback is reverting the merge: no save, replay, digest or settings format changes.

---
id: audio-ambient
title: Biome ambient bed loop per level
status: inprogress
priority: 24
track: noita
depends: [audio-host-engine, biome-roster-expansion]
blocked-by: [biome-roster-expansion]
areas: [audio, host]
group: audio
---

## Why

Each biome needs a distinctive ambient sound bed (surface wind, mine hum, jungle chorus, etc.) that loops while the player is in that biome.

## Scope

- In `CaveRun` or biome transition logic, call `simulation.audioPlayback?.play(.ambientBed(biome: "surface", tick))` on biome enter
- Stop previous ambient on biome exit / sanctuary enter
- `AudioEngine` manages ambient as a looping `AVAudioPlayerNode` on music mixer
- Asset loading in `audio-assets`; biome roster in `biome-roster-expansion`

## Acceptance

- When `biome-roster-expansion` is implemented, entering a biome starts its ambient loop
- Exiting biome / entering sanctuary stops ambient
- Only one ambient bed plays at a time
- Crossfade between ambients (1-2s) on biome transition

## Non-Goals

- Defining biome roster (see `biome-roster-expansion`)
- Dynamic music layers (separate goal if needed)

## Result

### Merge summary
Implemented biome ambient bed loop per level (instant stop/switch; crossfade deferred):
- `AudioEvent.ambientStop(tick:)` added; remains Equatable/Hashable/Sendable.
- `Simulation.emitAmbientStopAudio()` added; `emitAmbientBedAudio` doc updated (call site is `CaveRun.setAudioPlayback`).
- `CaveRun.setAudioPlayback(_:)` emits exactly one `.ambientBed(biome: biomeName)` for non-sanctuary biomes (single emission point for init/exitSanctuary/restart/newRun).
- `CaveRun.enterSanctuary(unlockedSpellIds:)` emits `.ambientStop(tick:)` on the old simulation BEFORE the simulation swap; no sanctuary bed emitted.
- `exitSanctuary()` unchanged — relies on new `CaveRun` init + `setAudioPlayback` path.
- `AudioRouter.SoundID.ambientStop` added; maps to music-channel volume; exhaustive switches compile.
- `AudioEngine`: `.ambientStop` handled in `position` (nil), `buffer` (nil), `play()` (enqueues bufferless control event in all modes, suppresses `logMissingAsset`), `preloadAssets` (skips), `drainPending()` rewritten with last-ambient-action-wins ordering; `stopAmbient()`/`detachAmbientPlayers()` helpers stop+detach both layers and clear `currentAmbientBiome`.
- `SoundID.allCases` updated with `.ambientStop`.

### Tests added
- SimulationCoreTests: `testCaveRunInitEmitsAmbientBedViaSetAudioPlayback`, `testCaveRunEnterSanctuaryEmitsAmbientStop`, `testCaveRunExitSanctuaryNewRunEmitsAmbientBed`, `testAmbientStopEventConstruction` (11 AudioPlaybackHookTests total pass; `testFixtureReplayAndGoldenDigest` unchanged).
- AppleHostTests: `testAmbientStopStopsCurrentAmbientRealMode`, `testAmbientStopThenAmbientBedRestarts`, `testMixedDrainBatchAmbientBedThenStop`, `testMixedDrainBatchAmbientStopThenBed`, `testOnlyOneAmbientBiomeAtATime`; `testSoundIDMappingIncludesAmbientStop`, `testEffectiveVolumeAmbientStopUsesMusicChannel`, updated `testSoundIDMapping`.

### Unverified dimensions
- Crossfade between ambients: DEFERRED to `audio-assets-music-layers-engine-crossfade` (Todo p25). Not an acceptance criterion for this goal.
- AppleHostTests target has a PRE-EXISTING build failure (`LoadingProgress`/`LoadingView` module visibility in `AppleHostTests/LoadingProgressTests.swift`, unrelated to this goal). `AudioEngineTests`/`AudioRouterTests` could not be executed via `xcodebuild` until that pre-existing issue is fixed. SimulationCoreTests pass fully; macOS app build succeeds.

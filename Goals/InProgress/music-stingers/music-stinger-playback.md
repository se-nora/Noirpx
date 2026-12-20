---
id: music-stinger-playback
title: Play a stinger over ducked music in the audio engine
status: inprogress
priority: 30
complexity: 5
track: noita
depends: [audio-bus-ducking]
blocked-by: []
areas: [audio, host]
group: music-stingers
runner: claude
---

## Why

PLAN.md pillar 6. The music path (`AudioEngine.setMusicCue`, `MusicStream`) only
loops; a stinger is a 4 to 14 s one-shot that must not restart the biome music.

## Scope

Files: `AppleHost/AudioEngine.swift`, `AppleHost/MusicStream.swift` (a one-shot
mode or a separate one-shot stream), `scripts/bundle-music-assets.sh` (table rows
for the five wired stingers, written with no loop region),
`AppleHost/Resources/Audio/`, `AppleHostTests`.

1. `AudioEngine.playStinger(_ key: String)`, safe on any thread, applied on
   `audioQueue`, a no-op under `engineStartMode: .disabled`.
2. The stinger's file counts against `openMusicFileCap` (4): when the cap would be
   exceeded the quietest crossfade track is dropped first
   (`makeRoomForMusicFiles`), and the file is closed when playback ends.
3. While it plays the music duck uses the ducker from `audio-bus-ducking`,
   restoring after it ends. `BusDucker.noteTrigger()` there holds a duck for a
   fixed `idleSteps`, so this goal adds a trigger that holds for the stinger's
   length. The stinger's player is connected outside `musicMixer`, so the duck
   lowers the looping music and not the stinger; its level still follows the
   music volume setting and mute.
4. A second stinger while one plays replaces it; a stinger never changes
   `currentMusicKey`.
5. An unknown key logs once and plays nothing.

Non-goals: moment detection (`music-stinger-hooks`), boss stingers, new assets.

## Acceptance

- Test with the test log hook: `playStinger("sting/death")` records one stinger
  start and leaves `currentMusicKey` unchanged; two calls in a row record one
  replacement; an unknown key records an error and no start.
- A pure ducker test: a stinger trigger of N steps keeps the music gain at its
  duck target for N steps and releases afterwards; the explosion trigger's curve
  from `audio-bus-ducking` is unchanged.
- Open music files never exceed 4 in a test that plays a stinger during a
  crossfade (`peakOpenMusicFileCount`).
- Bundle script idempotent; `AudioManifest.json` has the five stingers.
- Existing music tests pass unmodified. Audible quality is not claimed.

## Result

Summary: `AudioEngine.playStinger` plays one of five bundled one-shot stingers
(run-start, level-complete, perk-taken, new-best, death) over the music. A
persistent stinger player feeds the master mixer. `BusDucker` gains a music hold
(`noteMusicHold`/`endMusicHold`), so the music ducks to 0.2 for the stinger's
length and releases with the existing 60-step curve. The 4-open-music-file cap
holds: the outgoing crossfade track is evicted and the target is spared.
Interruption, engine restart and failed-restart replay close the stinger and end
the hold. `scripts/bundle-music-assets.sh` bundles the five files and appends a
`stingers` section to `AudioManifest.json` (idempotent; `boss_*` stays
unbundled). `SoundCatalog` parses `stingers`. `docs/interfaces/host-and-input.md`
and `PLAN.md` describe it. No game moment calls `playStinger` yet; that is the
follow-up hooks goal.

Evidence: 126 hosted AppleHostTests across eight suites pass
(AudioEngineStinger 14, AudioBusDucker, AudioEngineMusicLayers,
AudioEngineMixer, SoundCatalog, MusicAsset, MusicStream,
AudioDeterministicGolden). Both bundle script self-tests pass,
check-test-inventory is ok, the warning gates pass, code review is APPROVE, QA
is PASS, and the visual check is PASS (title and cave-run, launched muted
headless).

Showcase scenario: none. This is an audio-only host change and nothing in the
game calls `playStinger` until the hooks goal, so no interaction can be shown.

Unverified dimensions:
- Audible quality and the depth of the duck.
- iOS and on-device behaviour.
- The real end-of-playback callback: it is only tested through
  `finishStingerForTesting`. If it never fires on a device, the hold still ends
  after N steps but the file stays open until the next stinger or an
  interruption.
- Exact decoded frame counts (checked within 4800 frames).
- A bad replacement stinger file closes the playing stinger first
  (close-before-open).
- The outgoing crossfade track is cut without a fade when a stinger needs its
  slot.
- The thread hop to `audioQueue` is exercised only through test hooks.

Known failing tests not caused by this branch:
- SimulationCoreTests `SnapshotAssemblyCacheTests/testRepeatedCleanBuildAllocatesNothing`
  (assertion at SnapshotAssemblyCacheTests.swift:423, sizes [48]) fails
  identically on plain main (checked in a detached main worktree).
- `ScenarioCaptureTests/testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits`
  failed once in a loaded run and passes alone on main.

Minor review nits left open: `PLAN.md:2423-2426` has an over-long line, and
`refreshMusicVolume` sets `stingerPlayer.volume` unconditionally.

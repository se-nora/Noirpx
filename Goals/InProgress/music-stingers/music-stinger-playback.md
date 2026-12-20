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

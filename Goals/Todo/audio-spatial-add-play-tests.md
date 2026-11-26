---
id: audio-spatial-add-play-tests
title: Add play()-level spatial audio tests
status: todo
priority: 10
track: noita
depends: [audio-spatial]
blocked-by: []
areas: [audio, host]
group: audio
# Previously incorrectly marked as merged (version 0.93.9).
# Worktree and branch exist but were never actually merged to main.
# The branch has a "fake merge commit" (3faa7c1 "audio-spatial-add-play-tests: merge agent/audio-spatial-add-play-tests into main")
# but no real merge commit on main. The goal was incorrectly marked done.
# Worktree: /Users/nora/Noirpx-worktrees/audio-spatial-add-play-tests
# Branch: agent/audio-spatial-add-play-tests
# Last commit: 3faa7c1 (ahead of main by N commits)
# Working tree: clean
# Action needed: Rebase branch onto current main, verify work, then run merge-goal.sh
---

## Why

Review found no test exercises the spatial plumbing through `AudioEngine.play()`: nothing sets `engine.listenerPosition` and asserts the pan/gain that reaches `router.sink`/`pendingItems`. `SpatialAudioTests` covers only the pure math. The goal explicitly requires "spatial math + pan/volume plumbing through play()", and the plumbing half is untested.

## Scope

Add focused tests in `AppleHostTests/AudioEngineTests.swift` (or new `SpatialAudioEngineTests.swift`) covering:

1. `listenerPosition` set, event right of listener → sink receives pan > 0, volume = baseVolume * gain
2. `listenerPosition` set, event left of listener → sink receives pan < 0, volume = baseVolume * gain
3. Event at listener position → pan 0, volume = baseVolume (full)
4. Event beyond `maxDistance` → gain 0 (volume 0)
5. `.ambientBed` with listener set → pan 0, gain 1 (volume = master * music only)
6. No listener set → pan 0, gain 1 (legacy behavior) — assert pan explicitly
7. Gain multiplication: master 0.5, event 30 cells away (gain 0.5) → captured volume 0.25
8. `AudioEvent.position` extraction for all 5 positional cases (explosion, spellCast, creatureHurt, creatureDeath, materialContact)
9. `GameModel.update(at:)` clears `listenerPosition` when `currentBundle` is nil

All tests use `.skipped` engine mode and `router.sink` capture.

## Acceptance

- All new tests pass on macOS (xcodebuild) and SwiftPM (`swift test`).
- Tests are deterministic (no flakiness).
- Coverage includes all AudioEvent positional cases.

## Non-Goals

- Real AVAudioEngine integration tests (hardware-dependent).
- Thread Sanitizer tests (separate goal).

## Result

Previously marked as merged but never actually merged to main. Worktree and branch exist at /Users/nora/Noirpx-worktrees/audio-spatial-add-play-tests with branch agent/audio-spatial-add-play-tests. Needs rebase and proper merge via merge-goal.sh.
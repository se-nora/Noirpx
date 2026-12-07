---
id: ios-audio-session-spatial
title: iOS audio session category for spatial ambient and SFX
status: planning
priority: 25
track: noita
depends: [audio-assets-music-layers, audio-ambient-beds, audio-spatial]
blocked-by: []
areas: [audio, app-host, tooling]
---

## Why

PLAN.md open decision: "iOS audio session category: `.ambient` with `.mixWithOthers` (non-interrupting, mixes with other apps' audio). Recorded here as an open decision — may need adjustment for spatial/ambient goals." The audio engine (merged 0.88.2, 0.90.1, 0.93.0) and spatial audio (0.93.0) work on macOS. On iOS, the default `.ambient` category ducks or mutes when other audio plays, breaks spatial headphone rendering, and prevents background audio for ambient beds. This goal selects and verifies the correct `AVAudioSession` category and options for Noirpx's spatial + ambient + SFX mix on iOS.

## Scope

**Audio (AppleHost):**
- `AudioSessionConfig` — selects category and options at app launch and on route change
- Target: `.playback` with `.mixWithOthers` and `.allowBluetooth` for spatial headphone rendering, or `.ambient` with `.mixWithOthers` if background playback not required
- Category activates on app launch; re-activates on interruption end and route change
- Audio engine init order: session config → `AudioEngine` → `AudioVoicePool` → `AmbientBedPlayer`
- Ducking behavior: music ducks for SFX/ambient (from `audio-mixer-5bus-stealing`), not interrupted by system sounds

**Integration:**
- `AudioEngine` calls `AudioSessionConfig.activate()` on init; `deactivate()` on app termination
- `GameModel` observes `AVAudioSession.interruptionNotification` and `routeChangeNotification` to pause/resume
- iOS-specific; macOS uses default audio (no session)

**Tests:**
- Unit test: session config activates correct category and options
- iOS headless test: play ambient bed + SFX simultaneously, verify no ducking/muting from other apps
- iOS headless test: interruption (phone call) pauses audio, end of interruption resumes
- iOS headless test: route change (headphones plugged/unplugged) reconfigures spatial renderer

## Acceptance

- iOS build plays ambient beds, music stems, and SFX simultaneously without system ducking
- Spatial audio (binaural) works on wired and Bluetooth headphones
- Phone call interruption pauses audio; audio resumes correctly after call ends
- Headphone plug/unplug reconfigures without crash or silence
- Background behavior: audio continues when app backgrounds (if `.playback` chosen) or mutes gracefully (if `.ambient` chosen) — decision recorded in PR
- `swift test --parallel -c release` passes

## Result

Written at delivery.

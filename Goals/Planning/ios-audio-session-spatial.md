---
id: ios-audio-session-spatial
title: Recover audio after route and engine configuration changes
status: planning
priority: 25
track: noita
depends: []
blocked-by: []
areas: [audio, app-host]
---

## Why
The audio engine sets the session category and handles interruptions
(`AppleHost/AudioEngine.swift`), but nothing observes
`AVAudioSession.routeChangeNotification` or `AVAudioEngineConfigurationChange`.
Plugging or unplugging headphones, or switching Bluetooth output, can stop the
engine and leave the game silent.

## Scope
Observe both notifications. Restart the engine and its players after a
configuration change, and reactivate the iOS session after a route change.
Out of scope: changing the session category, interruption handling, spatial
rendering and ducking.

## Acceptance
- A test posts each notification and the engine is running and playing again
  afterwards; repeated notifications do not duplicate players or observers.
- A macOS Release run keeps sound after the output device changes, or the
  check is reported as unverified.
- Behaviour on a physical iPhone is reported as unverified.

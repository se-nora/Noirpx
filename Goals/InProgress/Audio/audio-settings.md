---
id: audio-settings
title: Master/music/sfx volume, mute, persistence
status: inprogress
priority: 24
track: noita
depends: [audio-host-engine]
blocked-by: []
areas: [audio, host, settings]
group: audio
---

## Why

Players need volume controls. Settings should persist across runs and app launches.

## Scope

- `AudioEngine` already has `@Published masterVolume`, `sfxVolume`, `musicVolume`, `mute` (from `audio-host-engine`)
- Persist to `UserDefaults` on change
- Load on `AudioEngine` init
- Settings UI in HUD (later, `settings` goal) — this goal only ensures the model properties work

## Acceptance

- Changing `masterVolume` scales all output
- Changing `sfxVolume` scales SFX mixer only
- Changing `musicVolume` scales music/ambient mixer only
- `mute` silences all output
- Values persist across app restarts
- Default: master=1.0, sfx=1.0, music=1.0, mute=false

## Non-Goals

- Settings UI/HUD (see `settings` goal)
- Per-spell or per-material volume

## Result
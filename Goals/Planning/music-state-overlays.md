---
id: music-state-overlays
title: Low-health and world-event music
status: planning
priority: 31
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

`state/low_health` and `state/world_event` in `Assets/audio/music/` are unused.

## Scope

Planning decides the health threshold and its hysteresis, which
`world-dynamic-events` events count, and whether an overlay replaces the biome
track or layers over it within the cap of four open music files.

## Acceptance

- Planning replaces this with testable criteria for when each overlay starts and
  stops.

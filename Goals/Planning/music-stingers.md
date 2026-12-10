---
id: music-stingers
title: Play the music stingers
status: planning
priority: 30
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

Seven generated stingers in `Assets/audio/music/` are unused. Playing them
needs host-visible moments that do not exist yet: level exit, perk pick, new
best and death.

## Scope

Planning names each hook, decides whether a stinger ducks or replaces the
current track and how that fits the cap of four open music files, and keeps
`Sources/SimulationCore` free of audio.

## Acceptance

- Planning replaces this with testable criteria per stinger hook.

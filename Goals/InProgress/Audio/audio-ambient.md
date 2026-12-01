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
---
id: audio-spatial
title: Listener-relative panning/distance attenuation
status: inprogress
priority: 24
track: noita
depends: [audio-host-engine]
blocked-by: []
areas: [audio, host]
group: audio
---

## Why

Sounds should pan based on horizontal position relative to the player/character and attenuate with distance. This is optional polish after core playback works.

## Scope

- `AudioEngine.play(_:)` reads current listener position (character center) from `GameModel` / `SimulationSnapshot`
- Left/right pan based on event position x relative to listener x
- Volume falls off with distance (linear, clamped at max distance)
- No true 3D audio (AVAudioEnvironmentNode) — 2D panning + distance only

## Acceptance

- Sounds at player position: center pan, full volume
- Sounds far left: hard left pan, reduced volume by distance
- Sounds beyond max distance: silent
- Deterministic given same listener position and event position

## Non-Goals

- True 3D spatial audio
- Doppler or occlusion

## Result
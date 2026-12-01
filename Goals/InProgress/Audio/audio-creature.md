---
id: audio-creature
title: Hook creature hurt/death → audio events
status: inprogress
priority: 24
track: noita
depends: [audio-core, creatures]
blocked-by: [creatures]
areas: [audio, sim-rules]
group: audio
---

## Why

Creature hurt and death sounds provide combat feedback. Depends on the `creatures` goal which defines creature framework.

## Scope

- In `creatures` implementation (future goal), call `simulation.audioPlayback?.play(.creatureHurt(...))` on damage and `.creatureDeath(...)` on death
- Event payload: creature ID, position, damage (for hurt), tick
- No asset loading here; assets in `audio-assets`

## Acceptance

- When `creatures` is implemented, hurt/death sounds play at creature position
- No audio events emitted before `creatures` exists

## Non-Goals

- Defining the creature framework itself (see `creatures`)

## Result
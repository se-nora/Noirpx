---
id: audio
title: Audio engine and sound events
status: planning
priority: 25
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: ""
---

## Why

The game has no sound at all. PLAN.md pillar 6 (Presentation) lists "audio
(not yet queued)" as missing. Material interactions (water splashing, fire
crackling, explosions), spell casts, creature sounds, and ambient biome beds
are core to Noita-like atmosphere and gameplay feedback — players need to hear
what the world is doing.

## Scope

Define an audio event interface and event enum in the simulation core, platform
independent: material contact, spell cast, explosion, creature hurt/death,
ambient biome bed. The Apple host implements playback in a follow-up goal.
Rendering, UI, and simulation never mutate audio state; audio consumes game
state only.

## Acceptance

- An `AudioEvent` enum and an audio playback interface exist in a core module
  with no dependency on Metal, SwiftUI, or platform audio APIs.
- A test can trigger each event type and verify the interface is invoked with
  the expected event and position.
- The interface is Sendable and can be called from the simulation tick without
  blocking.
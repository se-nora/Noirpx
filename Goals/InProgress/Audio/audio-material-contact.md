---
id: audio-material-contact
title: Hook material reactions → audio events
status: inprogress
priority: 24
track: noita
depends: [audio-core, material-reactions]
blocked-by: [material-reactions]
areas: [audio, sim-rules]
group: audio
---

## Why

Material interactions (water splashing, fire crackling, acid hissing, etc.) need to emit audio events. This depends on the `material-reactions` goal which will define the reaction system.

## Scope

- In `material-reactions` implementation (future goal), call `simulation.audioPlayback?.play(.materialContact(...))` when a reaction occurs
- Event payload: material type, position, intensity (0-255 based on reaction magnitude), tick
- No asset loading here; assets in `audio-assets`

## Acceptance

- When `material-reactions` is implemented, material contact sounds play at correct position with intensity scaling
- No audio events emitted before `material-reactions` exists

## Non-Goals

- Defining the material reaction system itself (see `material-reactions`)

## Result
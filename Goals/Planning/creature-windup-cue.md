---
id: creature-windup-cue
title: Show a visible cue while a creature winds up
status: planning
priority: 38
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

`RenderFrameBuilder` maps `.windingUp` to the same animation state as
`.attack`, and no wind-up shows in the hexmage showcase. Players cannot read a
shot coming.

## Scope

One shared cue for every species that winds up, taken from published state,
with no simulation or digest change. Coordinate with
`creature-oneshot-animation-phase`, which changes when attack animations start
but adds no cue.

## Acceptance

- A headless render test shows winding-up pixels differ from idle and attack
  for each species that winds up.
- Fingerprints are unchanged, and the showcase frames show the cue.

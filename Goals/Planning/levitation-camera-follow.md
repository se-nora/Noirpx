---
id: levitation-camera-follow
title: Camera follow at levitation speed
status: planning
priority: 30
track: noita
depends: [levitation-noita-speed]
blocked-by: []
areas: [camera, rendering]
runner: claude
---

## Why

Levitation climbs at 1.5 cells/tick (90 cells/s). Whether the in-run camera
keeps the player comfortably in view at that speed, in particular on
iPhone-sized views, has not been measured.

## Scope

- Measure where the player sits in the view during a sustained climb and a fall,
  at macOS and iPhone-sized aspect ratios.
- Change the camera follow only if the measurement shows the player leaving a
  comfortable margin.
- Out of scope: levitation rules.

## Acceptance

- Defined by refinement from the measurement.

---
id: emissive-self-light-readability
title: Keep glowing materials and the dark cave readable
status: planning
priority: 30
complexity: 4
track: noita
depends: [surface-light-penetration-soft-shadows]
blocked-by: []
areas: [rendering]
group: ""
runner: claude
---

## Why

With the multiplicative composite the cave reads very dark, and lava and fire
light little around them and look dim themselves.

## Scope

Open product questions: should glowing materials have a self-light floor so
they read as glowing regardless of ambient, and should ambient (0.15) change?
Coordinate with `world-background-rendering`, which lights the empty-air
background. Needs the project owner's judgement of the look first.

## Acceptance

- To be specified at refinement, after the project owner answers the questions
  above.

## Result

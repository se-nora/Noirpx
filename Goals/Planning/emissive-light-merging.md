---
id: emissive-light-merging
title: Merge connected emitter cells into fewer area lights
status: planning
priority: 35
complexity: 6
track: perf
depends: [lighting-tile-light-culling]
blocked-by: []
areas: [rendering]
group: ""
runner: claude
---

## Why

Each lava or fire cell is its own light. This is needed only if per-tile
culling does not bring the dense lava scene to 8.3 ms of GPU lighting.

## Scope

Merge connected emitter cells into area lights. This changes the image, so the
project owner must accept a visual tolerance before the goal is specified.

## Acceptance

- To be specified at refinement, including the visual tolerance the project
  owner accepts and the lava-scene GPU time target.

## Result

---
id: camera-subpixel-follow
title: Scroll the camera at screen-pixel granularity
status: planning
priority: 24
complexity: 6
track: noita
depends: [rendering-pipeline-foundation]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

The camera center is interpolated as a float, but the projection rounds it to whole cells, so slow
movement still scrolls in cell-sized steps.

## Scope

- Decide whether the world should scroll at screen-pixel granularity, including how lighting, the
  HUD and aim mapping stay aligned.
- If yes, specify the projection and input-mapping change.

## Acceptance

- The decision and its reason are recorded in PLAN.md.
- If adopted: a test shows a quarter-cell camera move shifts the composited image by the matching
  number of screen pixels, and aim still maps to the pointed cell.

## Result

---
id: creature-figure-draw-cost
title: Creature figures that did not change are not drawn again
status: todo
priority: 34
complexity: 5
epic: performance
depends: [creature-figures]
blocked-by: []
areas: [rendering, renderer]
runner: claude
---

## Why

`CreatureFigureLayer` rasterizes every visible figure on every frame. With 162
creatures, figures add 5 to 7 ms to the CPU p95 of a frame on a Mac 40 to 70%
idle, and 6 to 10 ms on a fully loaded one, where one run of seven went over the
16.67 ms budget (PLAN.md).

## Scope

- Keep a figure's raster while everything it is drawn from (joints, state, tint,
  wind-up cue) is unchanged.
- Rasterize figures in parallel only if that is not enough.
- Out of scope: the end-to-end frame number (`render-frame-rate-harness`), and any
  change to how creatures look.

## Acceptance

- Pictures are byte-identical to those before the change, on Metal and CPU.
- A test shows that an unchanged crowd rasterizes no figure on the next frame, and
  that a change to any one input redraws exactly that figure.
- No new allocation per frame.
- `CreatureFigureLayerTimingTests` before and after, run alternately in one
  session with the machine's load recorded, is reported against a first target of
  4 ms p95 for the layer with 162 creatures. It does not wait for an idle machine.

## Result

Not started.

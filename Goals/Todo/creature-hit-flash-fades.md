---
id: creature-hit-flash-fades
title: Make the creature hit flash fade and follow the creature's shape
status: todo
priority: 34
complexity: 3
epic: creatures
depends: [creature-figures]
blocked-by: []
areas: [rendering, renderer]
runner: claude
---

## Why

A hit creature is a flat white figure for the whole flash: `isFlashing` in
`Sources/GamePresentation/CreatureFigureRasterizer.swift` is on or off, whatever
the remaining flash ticks. Only the figure's drawn pixels turn white. A long worm
is a featureless white bar until the flash ends.

## Scope

- Fade it in `CreatureFigureRasterizer`, which draws creatures for the Metal and
  the CPU path.
- Out of scope: the flash's duration and colour, the boss flash, simulation
  state, and the reduced-motion variant (`reduced-motion-takes-effect`).

## Acceptance

- The flash is white on the hit tick and fades as the remaining flash ticks fall:
  a test compares pixels at two or more remaining-tick values.
- It changes only the creature's drawn pixels; cells around the figure inside its
  bounding box keep their colour.
- Metal and CPU agree within 2/255 per channel.
- Simulation digests are unchanged.
- A showcase scenario shows a creature being hit; its MP4 path is in the QA
  evidence.

## Result

Written at delivery.

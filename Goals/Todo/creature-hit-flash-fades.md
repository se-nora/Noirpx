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

A hit creature turns into a solid white box for the whole flash. Seen by reading
the code at c33826542, not on screen: `applyHitFlash` in
`Sources/GamePresentation/CreaturePass.swift` computes `min(255, 255 + …)`, which
is white whatever the alpha, and writes it over the species' whole bounding box,
transparent pixels included.

## Scope

- `creature-figures` rewrites creature drawing and keeps a "white hit flash".
  First check whether the fault survived it. If it did not, deliver only the
  tests that pin the behaviour below.
- Fix it in whatever then draws the creature flash, on the Metal and CPU paths.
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

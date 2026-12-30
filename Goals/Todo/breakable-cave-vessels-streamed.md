---
id: breakable-cave-vessels-streamed
title: Place breakable vessels in the streamed world
status: todo
priority: 45
track: noita
depends: [breakable-cave-vessels]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
complexity: 6
---

## Why

Streamed Run uses its own generator, so the oil and water vessels the player can
break in Cave Run would be missing there (PLAN.md, Hostile caves).

## Scope

- Place the Cave Run oil and water vessels in the streamed world,
  deterministically and independently of chunk load order, reusing the vessel
  shape and contents.
- Same clearances where the streamed world has the thing to keep clear of.

Out of scope: new vessel shapes or contents; gunpowder barrels; rigid bodies.

## Acceptance

- [ ] A fixed test region of a daily seed holds oil and water vessels, at the same
      positions for any chunk load order, including vessels across chunk borders.
- [ ] Every placed vessel is intact (closed wood shell, one liquid, rock beneath),
      and none lies within 12 cells of the streamed spawn.
- [ ] In a simulation without creatures, an untouched vessel keeps its contents
      for 600 ticks.
- [ ] The streamed `terrainVersion` is bumped, and a headless screenshot or
      showcase scenario shows a streamed vessel.

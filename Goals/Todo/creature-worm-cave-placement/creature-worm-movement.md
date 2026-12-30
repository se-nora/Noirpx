---
id: creature-worm-movement
title: Let the segmented worms move through open caves toward the player
status: todo
priority: 47
complexity: 6
epic: creatures
depends: []
blocked-by: []
areas: [entities]
group: creature-worm-cave-placement
runner: claude
---

## Why
A worm placed in a cave today would stand still: `BurrowerStepper.step` moves only into a diggable cell, `.empty` is not diggable (`Material.isDiggable`), and the head only moves along its own row. A worm cannot cross open space, return through its own tunnel or reach a player above or below. Serves PLAN.md pillar 3 (Hostile caves); Noita's worms travel through ground and open caves.

## Scope
- The head steps to one of its 8 neighbours, toward the player when chasing, into empty, pass-through or diggable cells.
- With no blocking cell beside the head, it falls, which keeps it tied to terrain.
- Keep dig power as it is (small 60, large 90): the small worm does not dig `solid`.
- Files: `BurrowerStepper.swift`, `Creature.swift`, tests, one sandbox showcase scenario; docs that describe worm movement.
- Non-goals: placement in generated worlds (`creature-worm-cave-placement`), pathfinding, leaping, new species, worm art.

## Acceptance
- On a fixed layout, a large worm reaches a player on a different row through rock and across an open gap within a stated tick count; a small worm crosses an open gap to the player.
- A worm returns through its own tunnel.
- A small worm never enters `solid`.
- An unsupported worm falls.
- Segments never overlap, and `testBurrowersDigTiersByHardness` stays green.
- Same-seed replays match (scan and phased), and the save-rules version guard is checked.
- A showcase shows a worm crossing from rock into open cave.

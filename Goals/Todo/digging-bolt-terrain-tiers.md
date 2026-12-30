---
id: digging-bolt-terrain-tiers
title: Digging Bolt respects terrain hardness
status: todo
priority: 45
complexity: 4
runner: claude
epic: spells-and-wands
depends: [material-terrain-tiers]
blocked-by: []
areas: [spells, sim-rules]
---

## Why
The Digging Bolt flies through all nine terrain tiers, metal included, because it only stops at `solid` and indestructible cells.

## Scope
Decide dig, stop or pass from material catalog properties. The bolt digs topsoil, coal, permafrost and wood, and stops at sandstone, dense rock, volcanic rock, glass and metal. Behaviour on all older materials stays the same.

## Acceptance
- A test covers all nine tiers and the unchanged older materials.
- A same-seed replay matches.
- A showcase scenario shows the bolt digging a soft tier and stopping at a hard one.

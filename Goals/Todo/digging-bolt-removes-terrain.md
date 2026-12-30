---
id: digging-bolt-removes-terrain
title: Digging Bolt removes the terrain it flies through
status: todo
priority: 36
epic: spells-and-wands
depends: []
blocked-by: []
areas: [spells, sim-rules, sandbox-scenarios]
runner: claude
complexity: 3
---

## Why

Found by reading the code, not run: `dig_bolt` appears to remove nothing.
`ProjectileEntity.advanceDigging` returns the cells to dig, and
`Simulation.advanceProjectiles` discards them (`let (impact, _)`); nothing else
empties them. `DiggingSpellsTests` that expect dug cells seem to pass only
because the loose materials they place fall away by themselves. Digging is one of
the game's spells, and `digging-bolt-terrain-tiers` builds on it.

## Scope

- First confirm the defect with a test that uses material that cannot fall on its
  own. If the bolt does dig, record that in `## Result` and close with the test.
- Empty the dug cells in the simulation, deterministically and only in active
  chunks.
- Make the existing tunnel tests unable to pass without digging.
- Bump `SaveCodec.rulesVersion`.

Out of scope: which materials are diggable (`digging-bolt-terrain-tiers`).

## Acceptance

- [ ] A test where the diggable cells are supported fails on main and passes:
      `dig_bolt` empties them and leaves rock and non-diggable cells.
- [ ] A bolt over a frozen region changes nothing there.
- [ ] Two runs with the same seed give the same digest; `rulesVersion` is bumped.
- [ ] A time-boxed showcase scenario shows the bolt tunneling; its fingerprint is
      committed.

## Result

Written at delivery.

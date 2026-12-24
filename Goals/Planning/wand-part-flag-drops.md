---
id: wand-part-flag-drops
title: Give some dropped wand parts behavior flags
status: planning
priority: 45
complexity: 5
track: noita
depends: [wand-part-flag-semantics, wand-part-save-codec]
blocked-by: []
areas: [spell-system, sim-engine, persistence-core]
runner: claude
---

## Why

`alwaysCast`, `manaFree`, `noSpread` and `chainCast` change casting, but no
dropped or granted part carries one, so play cannot produce a flagged wand.

## Scope

Decide which part drops carry which flags (rarity by tier and source) and draw
them from seeded streams, so the same seed gives the same parts.

A restored save rebuilds a wand without flags. `wand-part-save-codec` must land
first, and the saved record of installed parts has to restore the wand's flags
(pickups and `WandPart.SaveState` already carry them). Flip the test that pins
a restored wand to no flags.

Out of scope: new flags, changes to what a flag does.

## Acceptance

To be written by the refinement pass.

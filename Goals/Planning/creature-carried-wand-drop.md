---
id: creature-carried-wand-drop
title: Wand-carrying creatures drop their wand as a pickup
status: planning
priority: 45
complexity: 6
track: noita
depends: [creature-corpse-loot-carry, creature-wand-casting-integration]
blocked-by: []
areas: [entities, spells]
runner: claude
---

## Why
This is the remaining acceptance line of creature-corpse-loot-carry: a
creature that casts through its carried wand drops that wand on death, and the
player can pick it up. It ties combat to the wand system the way humanoid
enemies in Noita-like games do.

## Scope
Add a .wand(Wand) case to LootDrop, carried by caster creatures
(creature-wand-casting-core adds wandController). On death the wand drops once
as a PickupEntity, in the carried-flask way: it is not duplicated by loot
rolls, and the creature's wand field is cleared. Collecting it appends it to
CaveRun.wands within the save bounds (minWandCount...maxWandCount). Render a
wand pickup glyph. Showcase: a caster is killed, its wand drops, the player
collects it, and the wand count increases; the MP4 path is part of the QA
evidence. Out of scope: wand-part decomposition (wand-part-loot-drops), and
save persistence of wand pickups (follows pickup-save-state).

## Acceptance
- A caster with a carried wand drops exactly one wand pickup on death, and the
  dropped wand has the same stats and slot loadout as the one it cast with.
- Loot rolls never add a second wand when a carried wand dropped.
- Collecting the wand pickup adds the wand to CaveRun.wands, with the
  full-inventory behavior chosen by the project owner.
- Two runs of the same seed and inputs give identical sessionDigest and pickups
  for 300 ticks through cast, death and pickup.
- The showcase scenario test asserts drop and collection within its time box,
  and its MP4 is rendered.

## Note from wand-part-loot-drops

Creatures already drop wand parts on death
(`SimulationCore/Session/WandPartDropTable.swift`): crawlers and bashers by
chance with weighted tiers, spitlings, burstbacks and turretmoths from a static
per-species loadout. Before Todo the project owner decides whether a killed
caster drops its whole wand, its parts, or both. When casting lands, compose
the caster's wand from that species' loadout.

Open before Todo: a project-owner decision on what happens when the player
picks up a wand while already carrying the maximum (refuse and leave it on the
ground, or swap with the active wand); creature-wand-casting-core and
creature-wand-casting-integration landing.

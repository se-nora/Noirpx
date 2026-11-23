---
id: cave-run-save-load
title: Cave Run save and load
status: inprogress
priority: 15
track: noita
depends: []
blocked-by: []
areas: [saves, sim-rules]
group: ""
---

## Why

A Cave Run that ends when the app quits has no permadeath stakes and no session
continuity. PLAN.md pillar 4 (Descent and run structure) lists "persistence of
runs (not yet queued)" as missing. Saving a run lets players resume across
launches and makes death meaningful.

## Scope

Extend `SaveCodec` to a v2 format that persists Cave Run state: `Simulation`
seed, tick, and `randomState`; every allocated chunk (position, material cells,
thermal state); queued future commands; and `FixtureCharacter` state
(position, grounded, verticalVelocity, verticalRemainder). Add save/load entry
points on `Simulation`. Spell projectiles, crafting session, and SpellMixRNG
stay unsaved (already documented exclusions). UI save/load slots are out of
scope — a separate goal.

## Acceptance

- A Cave Run advanced to tick M, saved, then loaded advances identically from
  tick M for the same seed and tick-indexed inputs.
- Save file round-trips without changing `digestVersion` or `rulesVersion`.
- Loading a save whose format version is newer than the codec supports throws a
  documented `SaveError`.
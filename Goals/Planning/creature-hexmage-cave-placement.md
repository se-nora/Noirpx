---
id: creature-hexmage-cave-placement
title: Place the hexmage in generated caves
status: planning
priority: 36
complexity: 5
track: noita
depends: [creature-wand-state-persistence]
blocked-by: []
areas: [worldgen, entities, world]
runner: claude
---

## Why

The hexmage exists only in tests and the sandbox, so players never meet a
caster.

## Scope

Add roster entries for deeper levels. Refinement picks the first level and the
budget, and tunes `shotHitPoints` and cadence, coordinating with
`creature-shot-damage-tuning`. The streamed run reads the same roster, so check
both worlds. Replace `testNoRosterOrSpawnPlanNamesHexmage` with a placement
test, and correct the docs that say the hexmage is in no roster.

## Acceptance

- A fixed-seed test pins the first level.
- A seeded run reaches a hexmage hit, and a save with a rostered living hexmage
  round-trips.
- Moved digests and fingerprints are re-recorded with reasons, and a showcase
  is included.

---
id: ranged-creatures-in-generated-caves
title: Spawn spitling, burstback and turretmoth in generated caves
status: inprogress
priority: 25
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [worldgen, entities, world]
runner: claude
---

## Why
`CaveBiomeRoster` (CaveBiomeRoster.swift) defines eight biome specs, one per level, and none lists
the ranged species `spitling`, `burstback` or `turretmoth`, so projectile damage to the player
never occurs in a normal run. The streamed run reads the same roster by band (level = band + 1),
so one change serves both worlds.

## Scope
- Add `CreatureRosterEntry` lines (count budget, depth scaling, spawn rules) for the three species
  to biome specs. Assumption: none in levels 1 and 2; spitling from level 3, burstback from
  level 4, turretmoth from level 5. Check each species' `spawnTags` (turretmoth is a stationary
  ground turret; spitling and burstback fly) against the biome's available cells so spawns land.
- Pin the placement with a test over all eight specs (first level per species, none below it).
- Re-record moved roster, cave-spawn or golden digests with the reason stated; bump
  `SaveCodec.rulesVersion` only if saved state or generation output of an existing seed changes
  in a way the existing bump rule requires.
- Out of scope: damage values (`creature-shot-damage-tuning`), new species, streamed spawn-plan
  logic (`streamed-creature-spawn-plan`, which also reads the roster; edits there are additive).

## Acceptance
- For a fixed seed set, generated levels 3 to 8 contain at least one ranged species where
  placed, and levels 1 and 2 contain none; asserted by a test, not a log.
- A seeded cave run reaches a player hit by a creature shot in a headless scenario or test.
- Existing roster and cave-generation tests pass with only intended digests re-recorded.

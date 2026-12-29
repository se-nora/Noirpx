---
id: creature-summoner-cave-placement
title: Place the summoner in generated caves
status: planning
priority: 47
complexity: 5
track: noita
depends: [creature-summoner-spawn-logic, creature-minion-ttl, creature-summoner-tests]
blocked-by: []
areas: [worldgen, entities, world]
runner: claude
---

## Why

The summoner has no roster row, so players never meet it even once spawning and
minion expiry work.

## Scope

Add summoner roster rows for deeper levels. Refinement picks the first level and
the budget, and tunes health, flee threshold and spawn cadence from observed
play. The streamed run reads the same roster, so check both worlds. The minion
stays unrostered and appears only through a summoner. Correct the "not spawned"
rows in `docs/interfaces/creatures.md`.

Decide before a roster gets a summoner: called minions add to `runKills`, while
`PLAN.md` withholds credit from boss adds because that summoning is endless.
`CreatureDocumentationTests.status(of:)` follows split profiles only; extend it
to summon profiles when a summoner is rostered.

Resolve before a roster gets a summoner: dead called minions stay in the
`CaveRun` `creatures` list until the level changes, and `SaveCodec` refuses more
than 2048 creatures. One summoner whose minions keep dying reaches that after
about 100 minutes at 60 ticks/s.

## Acceptance

- A fixed-seed test pins the first level that places a summoner, in Cave Run and
  in the streamed world.
- A seeded run shows a placed summoner calling a minion and that minion
  expiring.
- A save with a living summoner and minion round-trips, including the spawn
  timer and remaining lifetime.
- A test pins that no roster row names the minion.
- Moved digests and fingerprints are re-recorded with reasons, and a showcase
  is included.

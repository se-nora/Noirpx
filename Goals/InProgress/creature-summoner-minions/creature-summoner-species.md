---
id: creature-summoner-species
title: Summoner and minion species definitions
status: inprogress
priority: 43
complexity: 2
track: noita
depends: [creature-roster-breadth]
blocked-by: []
areas: [entities]
runner: claude
group: creature-summoner-minions
---

## Why
Add the creature kinds and species catalog entries that the summoner-minions feature depends on. The summoner needs its own kind; minions need their own kind (or reuse an existing kind); both need `CreatureSpecies` entries defining size, health, movement, palette, etc.

## Scope
- Add `summoner` case to `Creature.Kind` enum
- Add `minion` case to `Creature.Kind` enum (dedicated minion kind, distinct from existing kinds)
- Add `CreatureSpecies` catalog entries for `summoner` and `minion`
- Species use existing fields only (width, height, maxHealth, moveInterval, detectionRadius, attackMode, movementMode, paletteKey, etc.); no new species fields
- Reuse existing attack modes/movement modes; minion uses `.ground`/`.melee` like existing ground walkers
- Summoner uses `.stationaryTurret` or a new `.summoner` attack mode? Decide: reuse existing `.idle` state with spawn logic in `advance()`; no new attack mode needed

## Out of scope
- Spawn timer logic (sub-goal creature-summoner-spawn-logic)
- TTL expiration (sub-goal creature-minion-ttl)
- Tests (sub-goal creature-summoner-tests)

## Acceptance
- [ ] `Creature.Kind` includes `.summoner` and `.minion` cases
- `species(for:)` switch handles `.summoner` and `.minion` without fatalError
- `speciesCatalog` includes entries for `summoner` and `minion` ids
- Species entries use only existing `CreatureSpecies` fields (no new properties)
- Build succeeds; no logic changes to existing species entries
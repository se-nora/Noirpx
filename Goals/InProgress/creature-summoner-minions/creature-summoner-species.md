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

## Result

Added the `summoner` and `minion` creature kinds and species. The summoner is
4x4 with 8 health, flees when hurt and has no attack of its own. The minion is
a 3x2 melee walker with 2 health that drops nothing. Both are in the cavern
faction and reuse the generic hurt and death sounds. Nothing spawns them yet:
spawning and minion expiry are the sibling goals. The creature species gallery
shows both, sixth and seventh in the top row.

Follow-up added: `creature-summoner-cave-placement` (no open goal placed the
summoner in a cave).

Unverified:

- Size, health, speed, detection range and flee threshold have not been judged
  in play.
- Movement, the minion's bite, the summoner fleeing, hurt and death of both
  kinds have not been observed in play.
- Neither kind has been heard; tests show only that the audio keys have takes.
- The gallery was captured in the running app (headless). Player health was not
  reported there; the gallery test checks it every tick.
- No windowed muted launch, no iOS run, no physical iPhone and no performance
  measurement.

For the sibling goals: neither spawn logic nor minion expiry says whether its
new timer state is saved, which also decides `SaveCodec.rulesVersion`.
`creature-summoner-tests` asks for six tests and lists five.
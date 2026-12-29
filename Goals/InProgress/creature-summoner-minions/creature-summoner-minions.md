---
id: creature-summoner-minions
runner: claude
title: Creature summoner minions
status: inprogress
priority: 42
complexity: 2
track: noita
depends: [creature-roster-breadth, creature-summoner-species, creature-summoner-spawn-logic, creature-minion-ttl]
blocked-by: []
areas: [entities]
group: creature-summoner-minions
---

## Why
Summoner species call temporary minions that expire after a fixed duration. Creates dynamic threats that must be prioritized before they overwhelm the player. Adds a new creature archetype distinct from existing split-on-death mechanics: minions spawn during the summoner's lifetime, not on death, and have their own TTL.

## Scope
- New `summoner` Creature.Kind and species catalog entry
- New minion kind(s) that the summoner spawns periodically
- Summoner counts down a spawn timer each tick; on expiry, attempts `requestCreatureSpawn(minionKind)`
- Minions track TTL ticks; expire/die when TTL reaches 0
- Summoner and minions count against `maxAliveCreatures` cap via existing `requestCreatureSpawn`
- Minion spawns respect cap; if cap reached, no new minion spawns
- Deterministic spawn timing seeded from run seed (no wall clock, no RNG stream consumption beyond existing simulation RNG)

## Out of scope
- Minion AI beyond basic movement (reuse existing ground walker behavior)
- Summoner having attacks other than summoning
- Visual differentiation beyond existing paletteKey rendering
- Biome roster placement (handled by creature-roster-breadth dependency)

## Acceptance
- [ ] New `summoner` kind exists in `Creature.Kind` with species catalog entry
- [ ] New minion kind exists in `Creature.Kind` with species catalog entry
- [ ] Summoner spawns minions at deterministic intervals (fixed tick cadence)
- [ ] Minions expire after fixed TTL ticks
- [ ] Summoner spawns respect `maxAliveCreatures` cap
- [ ] Deterministic replay: same seed = same spawn sequence
- [ ] Tests cover spawn timing, TTL expiration, cap enforcement, replay determinism

## Sub-goals
- `creature-summoner-species` — add summoner + minion kinds and species catalog entries
- `creature-summoner-spawn-logic` — implement summoner spawn timer + minion spawn in `Creature.advance`
- `creature-minion-ttl` — implement minion TTL expiration
- `creature-summoner-tests` — add XCTest coverage for spawn, cap, TTL, determinism
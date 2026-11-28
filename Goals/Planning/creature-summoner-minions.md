---
id: creature-summoner-minions
title: Creature summoner minions
status: planning
priority: 42
track: noita
depends: [creature-splitting-summons, creature-roster-breadth]
blocked-by: []
areas: [entities]
---

## Why
Summoner species call temporary minions that expire after a fixed duration. Creates dynamic threats that must be prioritized before they overwhelm the player.

## Scope
- `Summoner` species that spawns minions periodically
- Minions have a fixed TTL (time-to-live) in ticks, then expire/die
- Summoner and minions count against maxAliveCreatures cap
- Minion spawns respect cap; if cap reached, no new minion
- Deterministic spawn timing from run seed

## Acceptance
- [ ] Summoner spawns minions at deterministic intervals
- [ ] Minions expire after fixed TTL ticks
- [ ] Summoner spawns respect maxAliveCreatures cap
- [ ] Deterministic replay: same seed = same spawn sequence

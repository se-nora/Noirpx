---
id: creature-minion-ttl
runner: claude
title: Minion TTL expiration
status: inprogress
priority: 45
complexity: 2
track: noita
depends: [creature-summoner-spawn-logic]
blocked-by: []
areas: [entities]
group: creature-summoner-minions
---

## Why
Minions must expire after a fixed TTL (time-to-live) in ticks so they are temporary threats, not permanent additions to the creature population. Prevents minion swarms from accumulating indefinitely.

## Scope
- Add TTL-tracking state to `Creature` (e.g., `ttlRemaining`, `isMinion`) — only meaningful for minion kind
- In `Creature.advance()`, for minion kind: decrement TTL each tick; when TTL reaches 0, call `remove()` (mark dead) — same death path as hazard/material damage
- TTL value defined per species (fixed ticks, same for every run, deterministic)
- Minion death follows existing death handling in `CaveRun.advanceCreatures()` (blood, gold, split-on-death if applicable — minion splitProfile is nil)
- Minion TTL counts against `maxAliveCreatures` cap until it expires (existing cap logic handles this)
- Creature Equatable includes new fields

## Out of scope
- Minion death drops/loot beyond existing species definition
- Visual fade-out before expiration (presentation concern, not simulation)
- Configurable TTL per summoner (fixed per species)

## Acceptance
- [ ] `Creature` has TTL-tracking state for minion kind
- [ ] `Creature.advance()` decrements minion TTL each tick
- [ ] `Creature.advance()` calls `remove()` when minion TTL reaches 0
- [ ] Minion death processed by existing `CaveRun.advanceCreatures()` death handling
- [ ] Same run seed produces identical minion lifespan sequence
- [ ] Build succeeds; `Creature.advance` logic unchanged for non-minion kinds
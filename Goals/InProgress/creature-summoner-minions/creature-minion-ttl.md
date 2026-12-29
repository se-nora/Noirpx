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

## Result

Summoned minions now die of age after 600 ticks (10 s), so a summoner can no
longer pile them up. `CreatureSpecies.lifetimeTicks` holds the lifetime and
`Creature.advance` checks it before the death rule. No shipped world places a
summoner yet, so this shows only in the `summoner-calls-minions` showcase,
now long enough to include the first expiry. Its fingerprint was re-recorded;
no other fingerprint, `rulesVersion` or `runFormatVersion` changed.

Two departures from the text above:

- No TTL field and no countdown: age is the existing `phase` counter, so saves
  and equality already cover it.
- Expiry is not the full death path: an expired minion gives no kill credit and
  no loot. A minion killed by damage still counts.

QA skipped: the only area is `entities`, no host, presentation or Metal path
changed, and the code review and tester results cover all acceptance criteria.

Not verified: the showcase video played in motion, the running app,
performance, physical devices.

Follow-ups: dead minion records build up toward the 2048-creature save limit,
and player-killed minions can be farmed for kill credit; both are recorded in
`creature-summoner-cave-placement`. New: `creature-minion-expiry-cue`.
`creature-summoner-tests` now overlaps `CreatureSummonTests` almost completely.
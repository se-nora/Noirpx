---
id: creature-summoner-spawn-logic
title: Summoner periodic spawn logic
status: inprogress
priority: 44
complexity: 4
track: noita
depends: [creature-summoner-species]
blocked-by: []
areas: [entities]
runner: claude
group: creature-summoner-minions
---

## Why
The summoner must spawn minions periodically during its lifetime (not on death), at deterministic intervals derived from the run seed. This is the core behavior that distinguishes summoners from split-on-death species like broodmaw.

## Scope
- Add spawn-timer state to `Creature` (e.g., `summonerSpawnTimer`, `minionKind`, `spawnIntervalTicks`) — only meaningful for summoner kind
- In `Creature.advance()`, for summoner kind: decrement spawn timer each tick; when it reaches 0, call `requestCreatureSpawn(kind: minionKind, at: offsetFromSummoner)` and reset timer to spawn interval
- Spawn offset: deterministic static table (clockwise ring around summoner), first-valid-wins — reuse pattern from `SplitProfile.childOffsets`
- Spawn respects `maxAliveCreatures` cap via existing `requestCreatureSpawn` (returns nil when cap reached — no new minion)
- Deterministic: fixed tick cadence (no RNG consumption); spawn interval defined per species, same for every run
- Minion spawn position validated against world bounds by `requestCreatureSpawn`
- Creature Equatable includes new fields (or they're derived from kind)

## Out of scope
- Minion TTL expiration (sub-goal creature-minion-ttl)
- Minion AI beyond reuse of existing ground walker movement
- Visual/palette differentiation (reuse paletteKey)

## Acceptance
- [ ] `Creature` has spawn-timer-related state for summoner kind
- [ ] `Creature.advance()` decrements summoner spawn timer each tick
- [ ] `Creature.advance()` spawns minion via `requestCreatureSpawn` when timer expires
- [ ] `requestCreatureSpawn` cap enforcement prevents spawning when cap reached
- [ ] Same run seed produces identical summoner spawn sequence
- [ ] Build succeeds; `Creature.advance` logic unchanged for non-summoner kinds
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
## Result
A living summoner now tries to call one minion every 180 ticks, the first time
180 ticks after it starts living. It does not need to see the player, and it
uses no randomness, so the same run always gives the same minions.

The minion takes the first of six fixed spots beside the summoner where it can
stand safely without overlapping the player or a living creature. The attempt
is lost, not saved up, if the summoner is frozen or dead, the living-creature
cap is full, or no spot is free. This works in Cave Run and the streamed world.

Departure from the scope: there is no stored spawn timer. The timing comes from
the creature's existing `phase` counter, so the save format and rules version
are unchanged. The timer survives Save and Continue in Cave Run; streamed saves
hold no creatures, so there it restarts after a load.

Players cannot meet a summoner yet: neither kind is in any roster. Before that,
`creature-summoner-cave-placement` must settle kill credit for called minions
and dead minions piling up toward the 2048-creature save limit.

Showcase: `summoner-calls-minions` (minions at ticks 180 and 360).

Launch check: the Release macOS build succeeded and the app reached the title
screen under `scripts/noirpx-headless` (no window, no audio), then quit. A
windowed `--muted` launch was denied by the pass's permission mode and not run.

Not verified in the goal pass (before the delivery checks): the hosted app
tests, the iOS build, a windowed launch, any physical device, and balance or
feel in real play. Six later tests were not run with the feature disabled. No
test shows a successful call at offsets (-3,-1) or (4,1).

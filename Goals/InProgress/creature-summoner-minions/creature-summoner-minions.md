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

## Result

The summoner and its minions are complete as a simulation feature. A living
summoner tries to call one minion every 180 ticks (an attempt is lost, not
saved up, while it is frozen, at the creature cap or with no free spot), a
minion dies of age 600 ticks after its call, and calls respect
`maxAliveCreatures`. The sub-goals delivered it
(`creature-summoner-species` 0.463.0, `creature-summoner-spawn-logic` 0.470.0,
`creature-minion-ttl` 0.476.0), and `creature-summoner-tests` is delivered with
this goal. This delivery changes no code, tests or scenario; it verified all
seven criteria.

Players cannot meet a summoner yet, because no roster places one. The note
above that `creature-roster-breadth` handles placement is not what happened:
`creature-summoner-cave-placement` holds that work, including the dead minion
records that build up toward the 2048-creature save limit and the farming of
minions for kill credit.

Timing and lifetime both come from `Creature.phase`: there is no stored timer or
TTL field, and the cadence is the same for every seed. An expired minion gives
no kill credit or loot.

Verified on this branch: a focused release run (`CreatureSummonTests`,
`CreatureSpeciesTests`, `SummonerCallsMinionsTests`,
`ScenarioFingerprintTests`: 42 tests, 0 failures) and `scripts/checks.sh
--quick`. No new showcase, since nothing visible or behavioural changes;
`summoner-calls-minions` covers the feature.

Unverified: neither kind has been observed or heard in real play; balance and
feel are unjudged; the showcase has not been watched in motion. Apart from the
merge gate, which runs after this text is written, this pass built no macOS or
iOS app and ran no app launch, showcase render, physical-device test or
performance measurement.
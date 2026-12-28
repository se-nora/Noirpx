---
id: creature-summoner-tests
runner: claude
title: Summoner minion tests
status: todo
priority: 46
complexity: 3
track: noita
depends: [creature-minion-ttl]
blocked-by: []
areas: [entities, tests]
group: creature-summoner-minions
---

## Why
Verify the summoner-minions feature behavior: deterministic spawn timing, cap enforcement, TTL expiration, and replay determinism. Prevents regressions as the creature framework evolves.

## Scope
- New test file `Tests/SimulationCoreTests/CreatureSummonerTests.swift`
- `testSummonerSpawnsMinionsDeterministically`: same seed → same spawn ticks across two runs
- `testSummonerRespectsMaxAliveCreaturesCap`: fill cap, verify no new minions spawn
- `testMinionsExpireAfterTTL`: minion created at tick N, dead by tick N+TTL
- `testSummonerAndMinionsCountAgainstCap`: summoner + minions together count toward cap
- `testNoMinionSpawnWhenSummonerDead`: summoner removed → no further spawns
- Reuse existing test helpers: `requestCreatureSpawn`, `species(for:)`, `CaveRun` setup

## Out of scope
- Presentation/rendering tests
- iOS device tests
- Performance/benchmark tests

## Acceptance
- [ ] All 6 tests pass in `swift test --parallel -c release`
- [ ] Deterministic spawn: same seed produces identical spawn tick sequence
- [ ] Cap enforcement: no spawns when `maxAliveCreatures` reached
- [ ] TTL: minions die exactly at TTL ticks
- [ ] Test file compiles under `SimulationCore` test target
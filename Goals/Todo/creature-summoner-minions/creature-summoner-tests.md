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
delivered-with: creature-summoner-minions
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

## Result

No tests were written: the coverage had already landed with the spawn-logic and
TTL sub-goals. It is in `Tests/SimulationCoreTests/CreatureSummonTests.swift`
under other names, not in a new `CreatureSummonerTests.swift`, to avoid
duplicate tests.

| Planned test | Existing test |
|---|---|
| Deterministic spawn | `testTwoRunsCallIdenticalMinions` |
| Cap enforcement | `testFullCapForfeitsUntilTheNextBoundary`, `testStreamedSummonerCallsWithinTheLiveCap` |
| TTL | `testCalledMinionExpires600TicksAfterItsCall` |
| Summoner and minions count against the cap | `testFullCapForfeitsUntilTheNextBoundary`, `testExpiryFreesACapSlotForTheNextCall` |
| Dead summoner calls nothing | `testSummonerDyingOnTheAttemptTickCallsNothing` |

The acceptance asks for six tests; the scope lists five. The dead-summoner test
watches only up to the first call tick; later calls are ruled out by the
`guard alive` at the top of `Creature.advance`. No test shows a successful call
at offsets (-3,-1) or (4,1).

Run: `swift test --parallel -c release` filtered to `CreatureSummonTests` (28),
`CreatureSpeciesTests` (8), `ScenarioFingerprintTests` (5) and
`SummonerCallsMinionsTests` (1): 42 tests, 0 failures.
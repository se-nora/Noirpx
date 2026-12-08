---
id: explosion-damage-events
title: Every explosion of a tick damages creatures and the player
status: todo
priority: 19
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-engine, sim-rules, entities]
group: explosion-propagation
runner: claude
---

## Why

`Simulation.lastExplosionDamage` is a single optional `ExplosionDamageEvent` (`Sources/SimulationCore/Session/Simulation.swift:206`), overwritten by each explosion (`:2006`). When a chain reaction or two projectiles set off several explosions in one tick, only the last one damages creatures and the player; the others destroy terrain and hurt nobody. Chain reactions are exactly when damage should add up (PLAN.md pillar 1).

## Scope

- `Simulation` keeps the explosion damage events of the current tick as an ordered list (order of processing), cleared where `lastExplosionDamage` is cleared today (`Simulation.swift:775`). The single optional is removed, not kept beside the list.
- `CaveRun` applies every event of the tick to creatures (`Sources/SimulationCore/Session/CaveRun.swift:379`, `:442-447`) and to the player (`:591-604`), in list order, with the existing per-event damage rule. The test hook `testInjectDamage` (`CaveRun.swift:1396`) takes a list.
- Any other reader of `lastExplosionDamage` moves to the list in the same change.
- Defenses, immunities and typed damage apply per event exactly as they do for one event today.
- If damage totals of existing replays change, golden digests are re-recorded with `scripts/regenerate-golden-digests.sh` and `SaveCodec.rulesVersion` is bumped; if no golden contains two explosions in one tick, the goldens stay byte-identical and the Result says so.

Non-goals: the damage formula or falloff (`health-damage-system`, `player-typed-damage`), knockback, blast shape (`explosion-blast-shape`), publishing the events in `SimulationSnapshot`.

## Acceptance

- [ ] `grep -rn "lastExplosionDamage" Sources Tests` prints nothing.
- [ ] Unit test `two explosions in one tick both damage a creature`: a creature in range of two same-tick explosions loses the sum of both damages; with one explosion it loses one.
- [ ] The same test for the player.
- [ ] Unit test: a tick without explosions leaves the list empty, and events from tick N are not applied on tick N+1.
- [ ] `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass; the Result states whether any golden changed.
- [ ] Showcase: the group's combined scenario (parent `explosion-propagation`) shows the effect; this pass adds no scenario of its own and says so in the Result, because the change is only observable when two explosions share a tick.

## Result

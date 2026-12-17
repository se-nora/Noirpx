---
id: explosion-damage-events
title: Every explosion of a tick damages creatures and the player
status: inprogress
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

`Simulation.explosionDamageEvents` lists every explosion of a tick, and `CaveRun` damages the player for each one. Creatures read the single optional `Simulation.lastExplosionDamage`, overwritten by each explosion: when a chain reaction or two projectiles set off several explosions in one tick, only one damages creatures. Chain reactions are exactly when damage should add up (PLAN.md pillar 1).

## Scope

- `CaveRun` applies every event of `explosionDamageEvents` to creatures, in list order, with the existing per-event creature damage rule.
- `Simulation.lastExplosionDamage` is removed, with the painted-blast precedence it needs. Every reader moves to the list, and `testInjectDamage` takes only the list.
- Defenses, immunities and typed damage apply to creatures per event exactly as they do for one event today. The player rule does not change.
- If damage totals of existing replays change, golden digests are re-recorded with `scripts/regenerate-golden-digests.sh` and `SaveCodec.rulesVersion` is bumped; if no golden contains two explosions in one tick, the goldens stay byte-identical and the Result says so.

Non-goals: the damage formula or falloff (`health-damage-system`, `player-typed-damage`), knockback, blast shape (`explosion-blast-shape`), publishing the events in `SimulationSnapshot`.

## Acceptance

- [ ] `grep -rn "lastExplosionDamage" Sources Tests` prints nothing.
- [ ] Unit test `two explosions in one tick both damage a creature`: a creature in range of two same-tick explosions loses the sum of both damages; with one explosion it loses one.
- [ ] Player explosion damage is unchanged: the explosion tests in `PlayerDamageModelTests` pass unmodified.
- [ ] Unit test: a tick without explosions leaves the list empty, and events from tick N are not applied on tick N+1.
- [ ] `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass; the Result states whether any golden changed.
- [ ] Showcase: the group's combined scenario (parent `explosion-propagation`) shows the effect; this pass adds no scenario of its own and says so in the Result, because the change is only observable when two explosions share a tick.

## Result

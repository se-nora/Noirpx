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

Creatures now apply every event of `Simulation.explosionDamageEvents` in list order, each with the existing per-event rule (reach test, `applyDamage` with defenses, immunities and typed damage, hurt audio when health is lost, hit flash). A creature killed by an earlier event takes no later one. `Simulation.lastExplosionDamage`, its reset, and the painted-blast precedence code are gone; the painted blast is the first event of the list, so nothing else is needed. `CaveRun` has a single `testInjectDamage(projectilePaths:explosions:)`. The player rule and `CaveRun`'s player blast loop are unchanged. Docs (`materials-reactions.md`, `debris-particles.md`, `cave-world-and-cave-run.md`) describe the list.

Behavior consequence: chains and projectile blasts in the same tick as a painted blast now also hurt creatures; before, only the painted blast did.

Evidence:
- `grep -rn lastExplosionDamage Sources Tests` prints nothing.
- New suite `CreatureExplosionEventsTests` (7 tests, including `testTwoExplosionsInOneTickBothDamageACreature`, the empty-list and no-carry-over test for `CaveRun`, the `StreamedCreatures` apply-once test, and the painted-blast-first test) passes. 205 tests of 12 migrated suites pass with no assertion changed. The only edit in `PlayerDamageModelTests` is one argument in the non-explosion test `testCreatureShotAfterShooterRemoved`; its explosion tests are unmodified.
- `scripts/replay-gate.sh`: all 8 gated tests passed. `scripts/phased-replay-gate.sh`: 8 replay tests passed. No golden changed: digests are byte-identical, `SaveCodec.rulesVersion` stays 27, and no fingerprint files changed (`ScenarioFingerprintTests` passes).
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick`: pass (3534 xctest passed, 47 skipped; no new warnings).

No scenario of its own was added. The change is observable only when two explosions share a tick, and the parent group `explosion-propagation` ships the combined scenario that shows it.

QA skipped: no ui, rendering, host, audio, input, platform or assets area, the diff touches no AppleHost/, Noirpx.xcodeproj/, Sources/GamePresentation/ or .metal path, and the reviewer's APPROVE plus the tester's PASS give command results for every criterion. No visual check was required (`goalq visual-required`: not required).

Unverified: balance and lethality of long chains on creatures, and device performance and touch feel. Hurt audio reports the damage after defenses without capping at the health the creature had left (as for projectile hits); unchanged by this goal.

Follow-up for the owner of `creature-spawner-nests-destruction`: its Todo file still names `Simulation.lastExplosionDamage`; it should read `explosionDamageEvents`.

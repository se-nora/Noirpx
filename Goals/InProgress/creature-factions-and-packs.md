---
id: creature-factions-and-packs
title: Factions, infighting, pack alerts, and morale
status: inprogress
priority: 39
complexity: 7
track: noita
depends: [creature-species-framework, creature-pathfinding-unblock]
blocked-by: []
areas: [entities]
runner: claude
---

## Why
Noita creatures belong to factions and fight each other; packs retaliate together, and some wildlife is neutral until provoked. Noirpx creatures only know the player.

## Scope
Add a faction id and a relation matrix (hostile, neutral, allied), pack and group ids, alert propagation when a member is attacked, and morale rules (flee at low health, enrage on ally death). Include neutral wildlife and at least two mutually hostile factions. Creature-vs-creature damage uses the same damage/status path as player damage.

Default relations between species, without any faction setup: different species attack each other on proximity, creatures of the same species do not. Friendly fire stays a separate setting.

## Acceptance
- Two hostile factions fight when placed in range; same-faction creatures do not damage each other unless friendly fire is enabled. - Attacking one pack member alerts nearby allies within a radius; a neutral creature ignores the player until attacked. - Low-health morale causes retreat for cowardly species and enrage for aggressive species. - Pack fights replay identically and do not stall the tick loop.
- Two creatures of different species fight on proximity under the default relations; two of the same species do not.

## Result
First slice delivered: factions and relations (`CreatureFaction`, `CreatureRelation`, `CreatureRelations`; cavern and brood factions, skitter neutral to the player until provoked), creature-vs-creature melee through the player's damage path, a friendly-fire gate (`creatureFriendlyFire`, default off) for shots and blasts, target selection with lock hysteresis, and pack alerts (radius 32, one hop per tick, applied at the end of the tick). Save rules version 29 to 30 (flag 0x0008, fail-closed decode); digest words appended only for provoked or locked creatures, `digestVersion` stays 21, no golden digest moved. Showcase scenario `creature-faction-brawl` (58 ticks = measured tick 48 + 10, fingerprint recorded). Morale, non-melee creature targeting and streamed pack grouping are deferred to the follow-up goals `creature-morale-flee-enrage`, `creature-ranged-infighting`, `streamed-creature-packs`.

Checks: focused suites and `scripts/checks.sh --quick` green (xctest 4050 passed, 47 skipped; swift-testing 65 passed; 0 new warnings); code review APPROVE after two rounds; `--full` is run by merge-goal.sh.

Deviations and notes:
- `StreamedTerritoryAssignmentTests` aggroCandidate fixture skips neutral species (AC13: an existing suite was edited).
- `CreatureShotPlayerDamageTests` and two `PerkExpansionTests` set `creatureFriendlyFire = true` (spec R7); rules-version edits in `PickupSaveTests`, `SaveCodecTests`, `SaveRulesVersionGuardTests`; `SanctuarySaveFixtureTests` byte hash re-recorded.
- All 8 roster species are cavern, so real runs have no inter-species brawls; fights appear in authored scenarios and tests only.
- The pack alert generated-run test uses seed 5 level 7 (seed 42 forms no pack). A player counts as attacker only when a player projectile or blast hurt the victim; a dead attacker never locks; a lock on self is rejected at save decode; bite deaths keep the clearance-3 risk in tight caves.
- Scenario layout differs from the spec positions: the mate's lock lands on the same tick as the first bite (tick 48) and acts from the next. The scenario does not isolate "alerted" from "noticed by itself"; `CreaturePackAlertTests` proves the alert in isolation.
- New public `CaveRun.makePackLeader(creatureId:)` silently overwrites an existing `packId`; the interface doc does not say so (deferred doc minor).
- The AC10 bound test drives `CreatureTick` with 162 creatures (not `StreamedCreatures`); wall time is local, not device evidence.
- No golden moved although the spec predicted some.
- The brawl determinism test lives in `SandboxScenariosTests` because `SimulationCoreTests` does not depend on `SandboxScenarios`.

Unverified: macOS and iOS app launch (the diff touches no host or render code; the apps build in `--quick`), `--full` (merge-goal.sh), physical device, performance on device. Showcase MP4 (local, pruned with the worktree): `.goal/showcase/creature-faction-brawl.mp4`; stills at ticks 0, 40, 56 show the brawl, the first bite at tick 48 was not rendered as a still.

---
id: creature-summoner-cave-placement
title: Place the summoner in generated caves
status: todo
priority: 47
complexity: 6
epic: creatures
depends: [creature-summoner-minions, creature-summoner-tests, cave-run-creature-habitat-gaps, boss-arena-daily-seeds]
blocked-by: []
areas: [entities, worldgen, streaming]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
The summoner and its minions exist only in tests and the sandbox, so players never meet a creature that calls help. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- One roster row each on levels 6 and 8 in `CaveBiomeRoster`: `summoner`, budget 1, depthScaling 1.0, `validFloor`. So at most one per Cave Run level. Both are deep; level 7 is skipped as the most crowded. Level 6 is the first level that has one.
- The minion stays unrostered. Health, flee threshold, detection radius, the 180-tick call interval and the 600-tick minion life stay as they are; tuning needs play evidence and is not part of this goal.
- A killed minion gives no kill credit, as a boss add and an expired minion give none, so that a summoner is not an endless source of kills. It has no loot today.
- A Cave Run drops a dead minion from its creature list 60 ticks after its death (more than the 6-tick death animation), killed or expired. Without this the records pile up against `SaveCodec.maximumCreatureCount`. The corpse's age comes from saved state (for example `Creature.phase`), so a save and restore drops it on the same tick. No new saved field. Its remains in the world stay. `dismissCreatures` already clears pack and locked-target references.
- The streamed world reads the same roster, so bands 5 and 7 get summoners. Called minions there must survive the unload of their area and leave with the existing dead-creature retention.
- These are deterministic rule changes in shipped runs: bump `SaveCodec.rulesVersion`.
- Docs: `docs/interfaces/creatures.md` (status, biome matrix with a mark and legend line for a kind that only appears by summon, summon rules), `docs/interfaces/world-streaming.md`, `docs/interfaces/save-format.md`. `CreatureDocumentationTests` follows only split profiles today and is extended to summon profiles.
- Files also: `CreatureRosterBreadthTests`, `StreamedCreatureSpawnPlanTests`. Pins that a roster edit moves are listed in `cave-run-creature-habitat-gaps`.
- Non-goals: new species, spells or art, expiry cue (`creature-minion-expiry-cue`), pruning other creatures' corpses, saving streamed creatures, density limits.

## Acceptance
- [ ] The roster names `summoner` only on levels 6 and 8 and no roster names `minion`.
- [ ] The Cave Run breadth test finds a summoner on level 6 and on level 8 on at least one of its seeds each, at most one per level, and never on another level. The streamed sweep places it in bands 5 and 7.
- [ ] A run in generated terrain on the five daily seeds (`DailyWorld.seeds`; three on level 6, two on level 8): wherever a summoner was placed, it calls a minion and the minion expires. If no daily seed placed one, the test puts one on a valid floor of a generated level, so it never passes without a check.
- [ ] Killing a minion leaves the run's kill count unchanged; killing the summoner raises it by one. Its remaining minions live on until they expire.
- [ ] A dead minion is still listed during its death animation and gone 60 ticks after death. An undisturbed summoner over several thousand ticks keeps the creature list bounded.
- [ ] A save with a living summoner, a living minion and a dead minion restores to an equal digest, and the next call, expiry and removal happen on the same ticks as without the save. Frozen and capped summoners behave as before.
- [ ] Unloading a streamed area that holds a summoner and minions does not fail, and same-seed replays match at several worker counts.
- [ ] If `creature-density-tuning` has landed, levels 6 and 8 stay within its limits, counting living minions in the Result.
- [ ] Moved pins and fingerprints are listed with reasons. A showcase shows a summoner calling in generated terrain.

## Result

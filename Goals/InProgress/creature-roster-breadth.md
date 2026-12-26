---
id: creature-roster-breadth
title: Reach a varied bestiary across every biome
status: inprogress
priority: 46
complexity: 7
track: noita
depends: [creature-species-framework, creature-mobility-archetypes, creature-attack-archetypes, creature-defenses-and-status, creature-factions-and-packs, creature-spawn-ecology, creature-visual-identity, creature-corpse-loot-carry, creature-segmented-worms, creature-boss-encounters]
blocked-by: []
areas: [entities, docs-interfaces]
runner: claude
---

## Why
The individual mechanics only pay off if the roster is broad enough that each biome reads differently. This goal sets and verifies the actual breadth target so the work does not stop at three reskinned walkers.

## Scope
Fill the roster to at least eighteen original species spanning the movement, attack, defense, faction, and loot axes. Tune per-biome weights so every biome spawns at least four species with distinct silhouettes, and document the roster and coverage matrix in `docs/interfaces/creatures.md`. This goal adds species definitions and tuning, not new mechanics; missing mechanics belong to their own goal.

## Acceptance
- At least eighteen species exist, each with a unique combination of movement, attack, defense, faction, size, and loot profile. - Every biome spawns at least four species, and no two biomes share the same species set. - `docs/interfaces/creatures.md` lists every species, its stats, spawn tags, and the coverage matrix. - A fixed-seed capture gallery shows every species, and deterministic replays pass for each biome. - No species shares a name, silhouette, and palette with another; all names and art are original.

## Result

More kinds of creatures now appear, and there are more of them: level 1 goes from about 3 to about 5 per run, level 3 from about 4 to about 7 (nearly double), and level 7 from about 10 to about 13. At level 1 the extra ones do not attack. Nobody has play-tested whether this is too many; if it is, a follow-up can lower the numbers.

Added roster rows to the eight biomes (no new species, mechanics, stats, art or save format). 19 species are now rostered or come from a split of a rostered parent; hexmage and the two worms are not spawned. `docs/interfaces/creatures.md` lists all 22 with stats and the biome matrix. New showcase `creature-species-gallery` shows all 22 in one frame (the renderer draws a worm as its one head cell). "Distinct silhouettes" means distinct rectangle footprints only. "At least 18 species encountered" is shown on the Cave Run sample (16 placed, 2 by split).

Cave Run creatures per run, main -> branch (seeds 42 and 1-8, 1024x512; "attackers" includes the skitter, which is neutral until hurt):

| Level | Mean all | Mean attackers | Max attackers |
| --- | --- | --- | --- |
| 1 | 3.00 -> 5.33 | 3.00 -> 3.00 | 3 -> 3 |
| 2 | 2.44 -> 5.89 | 2.44 -> 3.44 | 4 -> 5 |
| 3 | 3.56 -> 7.00 | 3.56 -> 7.00 | 4 -> 8 |
| 4 | 4.22 -> 7.22 | 4.22 -> 5.44 | 5 -> 6 |
| 5 | 5.56 -> 7.67 | 5.56 -> 6.44 | 7 -> 8 |
| 6 | 5.78 -> 7.11 | 5.78 -> 6.11 | 6 -> 7 |
| 7 | 9.56 -> 13.44 | 9.56 -> 13.44 | 11 -> 15 |
| 8 | 7.22 -> 11.00 | 7.22 -> 7.56 | 8 -> 9 |

Level 1: crawlers and scuttlers are as before; the additions (cowardmite, healmender) flee or heal, and the healer makes fights somewhat longer. A test pins that no sampled level 1 run has more attackers than main's maximum of 3. Later levels gain new attackers, suicidegrub from level 2; no test limits their number. Level 3 nearly doubles.

Streamed density, separate sweep (creatures per chunk, bands 0-7): main 0.043, 0.020, 0.039, 0.051, 0.062, 0.064, 0.047, 0.049; branch 0.057, 0.039, 0.078, 0.081, 0.082, 0.092, 0.070, 0.074.

Behaviour to know about:
- Brood parents are rostered (splitwing levels 3 and 7, broodmaw level 6) and factions fight, so fights can thin a level before the player arrives; split children count against the creature cap (PLAN.md).
- A streamed save drops split children and keeps the gold they dropped, so a parent that returns after load can be killed for gold again. This is main's behaviour; broodmaw makes it more relevant.
- Placement gaps (documented and tested): slimeskimmer places nothing in either world, crystalstalker's unchanged level 5 and 8 rows place nothing in Cave Run. Goal `streamed-creature-habitat-gaps` covers only the streamed world; new goal `cave-run-creature-habitat-gaps` covers the Cave Run gaps. New goal `creature-density-tuning` covers attacker limits at levels 2-8.
- crystalstalker has budget 2 at level 4 because 1 rounds to 0 at that level's scale.

Tests that changed meaning:
- Budget tests are looser than main's. `testPopulationBudgetRespected`: was total <= min(20, 7 + 2*(level-1)); now each kind <= its effective budget + (largest pack - 1), and total <= min(20, sum of those limits). `testPerKindEffectiveBudget`: was selected <= countBudget; now selected <= that per-kind limit. Main met the old total because its rosters were small, not because the spawner enforced it.
- ParityTest and RenderGraphTests skip winding-up creatures (follow-up `creature-windup-raster-parity`); CreatureRelationsTests hostility allowlist goes from empty to 15 pairs (splitwing 9, broodmaw 6); BossSaveTests compares boss rewards only; BrushActionRunTests disables creatures; RenderFrameContractTests includes creatures that died this tick; PickupSaveTests clears packIds; SanctuarySaveCodecTests expects `creatureRelationsBlockFlag` in a level 1 save; CrawlerTests and CaveBiomeRosterTests list the new rows; the SanctuarySaveFixtureTests re-record rule now also covers a change in what the fixture level spawns.
- No determinism test was removed or weakened.

Moved pins, all because the rosters are wider (no version change), old -> new:
- CreatureDefenses deterministic replay (also in CreaturePathfindingTests) 0x3264fbf6f5e5c249 -> 0xa3425633f58d0bb8; StreamedRunReplay final state 0x76d839d49c0664a6 -> 0x18bdabdad76eaee9; CaveRun testPhasedReplayQuick_128x64 0x3580f00c962017ed -> 0x9f9371bf5ee4190d; testPhasedReplayWithHealth 0x227f9ccc0b74b6f6 -> 0x9d1929e0d2c415df; CreatureDefenses phased replay 0xed6450b17f731803 -> 0xf1a33562c10bb1ca; CaveRun testCrossSeed42_256x128PhasedSlow (slow tier) 0x35715544d63efb27 -> 0x43eb0ff5dd25e9fc (the old value passes with main's roster file restored).
- SnapshotDigestPinTests cave pins: 14684288481672229498, 17746315541862360841, 12940305340762151984, 745229093213456940, 7483832335606781931, 5977634756344547818 -> 18201570598398168273, 15541516971362490912, 17119577978004419214, 2317034220755941146, 4343968386034222995, 7048410294103294930.
- BiomeRegistryTests level 1 3478975482513364251 -> 18295344010634402497.
- CreatureRelationsSaveTests (bytes, digest): fixture (902670, 8749356720102489289) -> (902869, 2099754031411015005); seed 42 (899832, 14047577348759103920) -> (900146, 17921189830794979877).
- SanctuarySaveFixtureTests: bytes 902670 -> 902869; hash 11701808995628459060 -> 10228799631564547174; digest 8920276985480984228 -> 17608294974961150890.
- StreamedCreatureSpawnPlanTests: shallow 0x67C7B757C349076B, 0x16494E365515FBD1 -> 0xBF1C1E1DFB514C05, 0x1C0F3FBC117C7247; deep 0x2FB8A0A5922159AC, 0x70BA9249BADED58A -> 0xCC4CF7211DF0C624, 0x4FC34576A17031FF.
- Scenario fingerprints: guide-corridor-descent 27256ff7d942f7a9 -> 71e740a0b4c5ce7f; streamed-band-boundary 1d98d4ba02643ec4 -> 355c4b41b8700850; streamed-fall-death e89675a53120853c -> 72235a6219db8238; streamed-fall-then-hazard e7d215e883332a76 -> bcf6070df93a5421; streamed-lava-band 4ae506912875e72f -> 9e06e2493f6d12c1; streamed-lit-background abf16ba773a3be0d -> 8c5df6d66b626ea8; streamed-ranged-creature-shot 5ee4be3f1d9c8743 -> a70d98ce825f2d61; streamed-sanctuary-crossing c66d8a3249a08d2f -> a1f4efa02809b411; streamed-territory-aggro 28890f362df012e8 -> e15a830ba4ab62dd; streamed-territory-patrol 0528762923700081 -> 0ea990db008599aa; new creature-species-gallery 80c824238c530ec3.
- Territory scenario values: memberId 5 -> 6 (aggro, patrol); patrol wanderTargetDistance 27 -> 101, walkTargetDistance 19 -> 93, walkDirection -1 -> 1, wanderGap 150 -> 148, walkGap 158 -> 140, scriptMemberId 3 -> 4, scriptBlockedSkips 52 -> 121; followers and assignment tests exclude suicideBlast; new plain-wanderer contrast.
- Hosted catalog list (GameModelSandboxTests): `creature-species-gallery` appended.

Not verified: no newly added species was identified in a capture of a generated world; no hand-launched app (headless Release captures only; hosted tests run in the delivery checks), iPhone, performance (the streaming benchmark figures predate these rosters), difficulty or game feel. The gallery test proves every species is alive and in frame, not that it is easy to see; small dark creatures may be hard to tell apart in caves.

Undo: revert the whole merge; removing the rows in `CaveBiomeRoster.swift` alone also needs the pins above, the changed test expectations, the new breadth, gap and documentation tests and the docs reverted.

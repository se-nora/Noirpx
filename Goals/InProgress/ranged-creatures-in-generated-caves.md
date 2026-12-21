---
id: ranged-creatures-in-generated-caves
title: Spawn spitling, burstback and turretmoth in generated caves
status: inprogress
priority: 25
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [worldgen, entities, world]
runner: claude
---

## Why
`CaveBiomeRoster` (CaveBiomeRoster.swift) defines eight biome specs, one per level, and none lists
the ranged species `spitling`, `burstback` or `turretmoth`, so projectile damage to the player
never occurs in a normal run. The streamed run reads the same roster by band (level = band + 1),
so one change serves both worlds.

## Scope
- Add `CreatureRosterEntry` lines (count budget, depth scaling, spawn rules) for the three species
  to biome specs. Assumption: none in levels 1 and 2; spitling from level 3, burstback from
  level 4, turretmoth from level 5. Check each species' `spawnTags` (turretmoth is a stationary
  ground turret; spitling and burstback fly) against the biome's available cells so spawns land.
- Pin the placement with a test over all eight specs (first level per species, none below it).
- Re-record moved roster, cave-spawn or golden digests with the reason stated; bump
  `SaveCodec.rulesVersion` only if saved state or generation output of an existing seed changes
  in a way the existing bump rule requires.
- Out of scope: damage values (`creature-shot-damage-tuning`), new species, streamed spawn-plan
  logic (`streamed-creature-spawn-plan`, which also reads the roster; edits there are additive).

## Acceptance
- For a fixed seed set, generated levels 3 to 8 contain at least one ranged species where
  placed, and levels 1 and 2 contain none; asserted by a test, not a log.
- A seeded cave run reaches a player hit by a creature shot in a headless scenario or test.
- Existing roster and cave-generation tests pass with only intended digests re-recorded.

## Result

Merge summary: CaveBiomeRoster gained spitling (levels 3-8), burstback (4-8) and turretmoth (5-8), budget 2, depthScaling 1.0, appended after each level's existing entries (appending keeps existing streamed roll ranges). StreamedCreatureSpawn.creatureSafeDistance went 48 -> 50 so it covers the largest rostered detection radius (turretmoth 50). docs/interfaces/world-streaming.md, cave-world-and-cave-run.md, save-format.md and PLAN.md record the decision. terrainVersion 3, rulesVersion 32 and SimulationSnapshot.digestVersion 22 are unchanged (the snapshot digest excludes creatures and no generated cell changed). MARKETING_VERSION is left to merge-goal.sh.

Acceptance evidence: (1) CaveBiomeRosterTests.testRangedKindsFirstAppearAtLevelsThreeFourFive, GeneratedRangedCreatureTests.testGeneratedCaveRunsPlaceRangedKindsFromLevelThree (9 seeds, 8 levels), StreamedCreatureSpawnPlanTests.testRangedKindsPlaceOnlyFromTheirIntroductionBand. (2) GeneratedRangedCreatureTests.testSeed7Level6BurstbackShootsPlayerByTick26 (idle player, seed 7 level 6, burstback hit at tick 26, cause creatureProjectile, one owned projectile crossing the body, drop = shotHitPoints*1000) and the showcase scenario below. (3) Tester PASS: focused 349 passed/14 skipped; scripts/checks.sh --quick xctest 4271 passed/49 skipped, swift-testing 65 passed, warning gate PASS. Reviewer APPROVE at 43e49cafe; QA PASS WITH GAPS; PO ACCEPT.

Re-recorded on purpose: deep streamed plan pins (bands 2-7) 0x62935F1E85864CD0 -> 0x2FB8A0A5922159AC and 0xDFE50452ABAEE128 -> 0x7DA3D8F5A31EFA4D (shallow bands 0-1 pins unchanged). Streamed scenario fingerprints (denser deep roster changes the streamed creature plan): lava-band 17d082c2dd34534d -> 06893540a45ca6c4; territory-aggro eb6c6844322735bd -> f3be4315527831fa; territory-patrol 9d18dd792336bfa1 -> d565f34c195e3939; creature-encounter 811db9c18ee1745a -> d132d5b147adaee9; band-boundary 616439c7888f7743 -> 134fb98121ce62f4; fall-then-hazard 8f209124a9636b33 -> b5fcd94f61e67f4a; lit-background 35a3c1cab51bbc1f -> 112658bc179cd54b; biome-transition 4c2c297e3afdab0c -> 5ca504f934316527; new streamed-ranged-creature-shot 3b50b7a092af7e51. StreamedLavaBand (seed 3, edge 289, duration 238), StreamedTerritoryPatrol (seed 48, scuttler id 5) and StreamedTerritoryAggro (subject id 5) were re-authored so their intended interaction survives the denser roster. No hand-authored Cave Run fingerprint, GoldenDigests, level 1-2 golden or CreaturePackAlertTests seed-5 expectation moved.

Showcase scenario: streamed-ranged-creature-shot (seed 2, gallery band 6, planned spitling id 1 shoots at tick 23, player hit at tick 41 for 14 HP, durationTicks 47, no idle tail; test StreamedRangedCreatureShotTests). MP4: /Users/nora/Noirpx-worktrees/ranged-creatures-in-generated-caves/.goal/showcase/streamed-ranged-creature-shot.mp4 (frames 20-21 show HP 100 -> 86).

Unverified: the projectile in flight is not visible in the captured frames (frames 13-19 not rendered; the hit is proven by tests and the HP drop); five moved scenarios (territory-aggro, territory-patrol, fall-then-hazard, lit-background, biome-transition) were not rendered to video (the showcase script caps at 3), covered by tests and fingerprints; app builds, iOS build and checks --full are left to merge-goal.sh; gameplay feel and performance with the denser deep roster were not measured; two untracked comment-only scratch files (Tests/SimulationCoreTests/ScratchRangedSearch.swift, Tests/SandboxScenariosTests/ScratchStreamedProbe.swift) could not be deleted by agents and are not committed. Two doc-wording minors remain in docs/interfaces/cave-world-and-cave-run.md around lines 254-256 (the `air` rule is one row at pos.y+height+3; spawnRules also carries pack/group/legendary/rare/uncommon tags).

Next-goal input: creature-shot-damage-tuning is unblocked (needs shots taken on the way down levels 3-8 and time-to-first-hit); a guard test deriving creatureSafeDistance from the roster's largest detection radius would make that coupling structural; showcase capture could render in-flight projectile frames.

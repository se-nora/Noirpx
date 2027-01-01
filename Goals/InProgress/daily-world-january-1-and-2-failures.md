---
id: daily-world-january-1-and-2-failures
title: Make the daily worlds of January 1 and 2 pass every test
status: inprogress
priority: 1
epic: testing
depends: []
areas: [tests-infra]
runner: claude
complexity: 4
---

## Why

World tests start from the day's seed. With the next two days' seeds five tests fail on `main` (d64085231), so the
merge checks stop every delivery from 2027-01-01 00:00 UTC on.

Seed 14505432815329699679 (2027-01-01):

- `ParityTest/testRasterizeParitySingleTick`: "no creature is in view".
- `PlayerStatusSaveTests/testDecodeRejectsTamperedStatusBlock`: the status record is not where the test looks for it,
  counted from the end of the save.
- `SaveChecksumTests/testChangingFlagsToAnotherAcceptedValueFailsTheChecksum`: expects no optional block, the save has
  the creature relations block (flag 8).
- `WandPartSaveTests/testBlockBytesArePinned`: the flags byte is 72 instead of 64, the same block.

Seed 15663976888622373139 (2027-01-02):

- `CreatureFactionCombatTests/testStreamedTerritoryMemberEngagesOnlyWithinDetectionAndKeepsItsLock`: the territory
  member locks on to nothing where the test expects the splitwing beside it.

The first four look like tests that take something about the world for granted. The cause of the fifth is not known.

## Scope

- Find the cause of each failure. A fault in the game is fixed in the game; a wrong assumption is fixed in the test,
  without loosening what it checks.
- Look for the same assumptions in other tests of the same kind and fix them with it.
- Run the package and hosted suites with the seeds of 2027-01-01 to 2027-01-10 (UTC) once and fix what fails there too,
  so the next days do not stop deliveries again. A failure that needs a larger change becomes its own goal, with the
  date from which it fails.
- Non-goals: pinning, skipping or replacing a seed; more than five worlds in a committed test; changes to world
  generation or the save formats.

## Acceptance

- The five tests pass with `NOIRPX_WORLD_SEED` set to each of the ten seeds and with the current day's seed.
- For each of the five, `## Result` names the cause and says whether it was in the game or in the test.
- The slow package suite passes with the seeds of 2027-01-01 and 2027-01-02; the results for the other eight are in
  `## Result`, with a goal for whatever is left.
- Each changed test still fails when the behaviour it covers is broken; `## Result` says how that was checked.

## Result

Short chain: complexity 4, no hard area. Only test files changed. All failures came from what the tests assumed about
the day's world; the game did what it should in each.

| Test | Fails on | Cause (test) | Now |
|---|---|---|---|
| `ParityTest/testRasterizeParitySingleTick` | 01-01 | expected a creature near the spawn | adds a crawler in view |
| `PlayerStatusSaveTests/testDecodeRejectsTamperedStatusBlock` | 01-01 | the world spawned a pack, so the save holds a creature relations block | clears the relations first |
| `SaveChecksumTests/testChangingFlagsToAnotherAcceptedValueFailsTheChecksum` | 01-01 | the same block | the same |
| `WandPartSaveTests/testBlockBytesArePinned` | 01-01 | the same block (flags 72, not 64) | the same |
| `CreatureFactionCombatTests/testStreamedTerritoryMemberEngagesOnlyWithinDetectionAndKeepsItsLock` | 01-02 | picked a member at the edge of the simulated region, so the enemy beside it was evicted | picks a simulated, hostile member with no other enemy near |
| `StreamedTerritoryAssignmentTests/testWanderedMemberKeepsMembershipAcrossRepopulation` | 01-09 | looked for a member at two places; about one place in three has none | looks at up to 24 places in the same world |

The sixth was not in the goal; the run over ten days found it. The same assumptions are also gone from
`StreamedCreaturesTests`, `CreatureExplosionEventsTests` and the other tests in `StreamedTerritoryAssignmentTests` and
`CreatureFactionCombatTests`.

Each changed test was run against a deliberately broken game and failed: creatures not drawn, the status check
removed, the checksum range shortened, two saved fields swapped, membership dropped or kept too long, killed creatures
respawning, the list of blasts not cleared, and creatures engaging beyond their detection range.

Results with the seeds of 2027-01-01 to 2027-01-10:

- World-generating package classes (180), slow tests on, final code: all ten pass, 2647 tests and 58 Swift Testing
  tests each, 4 skipped.
- Full slow package suite: 01-01 and 01-02 pass, 5660 tests each, 19 skipped. This ran before the last commit, which
  changes three test files. The other eight days ran only the 180 classes, because the rest does not use the day's world.
- Hosted suite, before the last commit, which changes no hosted test: all ten pass, 1173 tests each, 1 skipped.

Nothing of these ten days is left over. `PickupSaveTests` fails on 01-08 only together with the larger witch and is
fixed in `larger-witch-body`.

Three tests pass on all ten days but still need the day's world to have a creature near a fixed path:
`testWanderedCreatureKeepsIdentityAndIsNotRespawned`, `testRunPopulationAssignsCreaturesToTheirSpawnTerritory` and
`testCreaturesStayInSimulatedChunksWhileStreaming`. `ParityTest`'s multi-tick and light map tests do not check that a
creature is in view.

Seen on 01-07 and left alone: a splitwing and a skitter stood side by side without biting until the skitter hopped
away. The splitwing walks instead of flying and cannot step off a ledge one cell high; `creature-flight` covers that.
The skitter later died with its 2 hit points intact and no damage recorded. The cause was not investigated;
losing its floor or a blocking cell in its body would look like this (`HopperStepper.deathRule`), which
`creatures-fall-instead-of-dying` is to change.

`NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passes on the final code.

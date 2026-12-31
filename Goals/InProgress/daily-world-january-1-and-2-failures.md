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

---
id: test-suite-fable-verdicts
title: Judge the remaining tests and carry out the deferred verdicts
status: inprogress
priority: 2
epic: testing
depends: [test-suite-profile-and-prune, boss-arena-daily-seeds]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 8
---

## Why

`test-suite-profile-and-prune` judged 392 tests and 14 script self-tests. The other classes sit in files that
`boss-arena-daily-seeds` changes, were not reached, or are under 5 s, and 23 verdicts were not carried out.
`docs/test-suite-audit.md` lists all of them.

## Scope

Judging follows `docs/test-suite-audit/fable-packet-recipe.md`: every verdict comes from a Fable subagent on evidence
without the pass's opinion. `docs/test-suite-audit/fable-batches.tsv` maps each batch to its classes.

To judge:

- the held classes of 5 s or more, 27 batches: worldgen-2, worldgen-3, streamed-4, streamed-5, saves-1 to saves-4,
  saves-6 to saves-9, replay-1, presentation-1 to presentation-3, presentation-5, presentation-6, presentation-8,
  presentation-10, hosted-run-3, hosted-run-4, hosted-run-6, hosted-io-1 to hosted-io-3, hosted-io-6;
- the free classes not reached, 9 batches: worldgen-4, saves-5, replay-2, presentation-7, presentation-9,
  presentation-11, hosted-run-5, hosted-io-4, hosted-io-5;
- the classes under 5 s: 416 classes, 4,471 tests, 251.7 s in the baseline run;
- `HeadlessWatchdogTests` (4 tests);
- the `worldgen-1` classes again, on the merged code, with `docs/test-suite-audit/verdicts/worldgen-1.md` as input.

Deferred verdicts, by test:

| test or change | verdict |
|---|---|
| `BossArenaGenerationTests/testPlacementSucceedsOnThreeHundredSeeds` | covered |
| `BossArenaGenerationTests/testArenaKeepsTheSpawnShaftOnEnclosedSeeds` | cheaper |
| `BossArenaGenerationTests/testNoLooseMaterialBesideTheDoor` | cheaper |
| `BossArenaGenerationTests/testArenaKeepsSpawnGoalVaultsAndStructures` | cheaper |
| `BossArenaGenerationTests/testFlagOffLeavesEveryLevelWithoutAnArena` | cheaper |
| `BossArenaGenerationTests`: pinned-seed kind assertions of `testArenaKeepsTheSpawnShaft`, seed 42 in `testTooSmallWorldHasNoArena` | part of a keep |
| `CreatureRosterBreadthTests/testCaveRunSamplePlacesEveryRosteredSpeciesButTheListedGaps` | cheaper |
| `CreatureRosterBreadthTests/testSameSeedRunsMatchAtEveryLevel` | cheaper |
| `CreatureRosterBreadthTests/testLevelOneAddsOnlyHarmlessCreaturesToMain` | cheaper |
| `NestPlacementTests/testFullMatrixOneToFiveValidNests` | cheaper |
| `NestPlacementTests/testPlacementTime` | low value |
| `StreamedPregenerationTests/testOffOnAndDelayedRunsMatchEveryStep` (selected by the TSan gate) | cheaper |
| `StreamedRunBodySplashTests/testEntryThrowsExactlyOnceFromEveryHeight` | cheaper |
| `StreamedRunTests/testPriorityRunKeepsGrownViewResident` and `testRunFollowsPriorityPolicy` (merge into one) | cheaper |
| `StreamedWorldSlowTests/testDifferentPocketMaterialsAreNeverAdjacent` | cheaper |
| `StreamedWorldSlowTests/testReplayDigestsEqualEveryTick` | covered |
| `LevelCompleteTransitionTests/testDigToExitFromEveryHeightAboveTheBand` | cheaper |
| `LevelCompleteTransitionTests/testDigToExitReachesTheSanctuaryWhateverTickItDigsOn` | cheaper |
| `LevelCompleteTransitionTests/testDigToExitLeavesNoPaintForLevelTwo` | duplicate |
| shared CaveRun row in `Sources/HUDRender/UICatalog.swift` (rest of `testShopSmallPhoneEntriesDrawALitReroll`) | cheaper |
| doc comment in `StreamedLavaBand.swift` | trim |
| `WandLightDarkCaveTests/testSheRunsTurnsAndStopsAtTheTicksTheRationaleNames`, `testTheGlowSlidesAlongTheCeilingWithTheTip`, `testTheTipChangesSideAtTheTurn` (share one play) | cheaper |

Also in scope:

- Repeat the covering proofs that rest on `StreamedRunReplayTests` and `StreamedWorldPriorityReplayTests` if
  `boss-arena-daily-seeds` changes more than imports, seed literals or comments there.
- Hosted tests that type seeds 42 and 2 take the daily seeds (`AGENTS.md`).
- The shared play of the three `WandLightDarkCaveTests` was tried and reverted: a static cache saves nothing when the
  unit runner puts the three tests in separate processes. A version that saves must run them in one process or make
  them one test.
- Break the hosted assertion that the screen is `.playing` after dig-to-exit, and the three new checks of
  `scripts/test-checks-build-gate.sh` (TSan build step, step CPU lines, benchmark gate variable), and record that each
  fails.
- `README.md`: the gate's lanes, the separate ThreadSanitizer build and `NOIRPX_BENCHMARK_GATE`. Its `--rerun`
  paragraph (about line 352) also says `--rerun` runs every build `--full` does, which is now false: `--full` has a
  `--tsan-build` step (`scripts/checks.sh:592`) that `--rerun` does not.

Cost, as measured on 2026-12-30 (`usage_report.py 2026-12-30`): 8 runs of the Fable reviewer agent, $27.04 list price,
$3.38 a run at an average context of 68k. They judged 11 batches and one re-judgement, so a batch costs about $2.5 at
most. The 36 unjudged batches and the `worldgen-1` re-judgement come to about $90. The normal caps are $100 a pass and
$120 a goal (`scripts/runners/claude.json` of the loop skill), so judging and carrying out all of it does not fit under
them. Split the goal, or take the batches in order of step time until the cap and file the rest.

Product owner: start with the 23 deferred verdicts, then judge batches by step time.

Out of scope: timing on a quiet machine (`test-suite-quiet-timing`), build and lane changes.

## Acceptance

- Every batch above has a verdict with every test named under `docs/test-suite-audit/verdicts/`, or is listed with why
  it was not judged.
- Every deferred verdict is carried out in its own commit or listed with why not.
- Each deletion lists verdict, reason and saving; `covered` and `duplicate` also name the covering test, the break and
  the assertion that failed under it.
- For determinism, replay, save/resume and thread safety guarded by a deleted or cheapened test, a surviving test is
  shown failing under a deliberate break.
- Test counts reconcile; `scripts/checks.sh --full` passes with no new warning; `git diff main...HEAD --
  Tests/ScenarioFingerprints` is empty.
- `docs/test-suite-audit.md` and its tables are current.

## Result

Done (details in `docs/test-suite-audit.md`):

- Deferred verdicts: 18 done, 4 overtaken, 1 not done (row 16, empty chunks in the body splash test: chunk generation
  is not the cost). Extras: hosted typed seeds, break proofs, README lanes. `worldgen-1` re-judged.
- Judged and recorded only: worldgen-3, worldgen-2, saves-1, presentation-1 (130 tests). Nothing from them is carried
  out, and no break proves their duplicate/covered verdicts yet. 32 batches are not judged.
- Tests: package XCTest 5,681 to 5,673 (lists taken before the rebase), hosted 1,174 to 1,173.

Not met: ten headless state routes still run on fixed seeds, including `sanctuary-shop-bought` (42) and `streamed-hurt`
(2), which type the seeds this goal asked to replace; their scripts or assertions depend on the seed.

Follow-ups filed: `test-suite-apply-judged-batches`, `test-suite-judge-slow-batches`,
`test-suite-judge-remaining-batches` (also takes the classes under 5 s and one unjudged test that arrived from `main`),
`hosted-route-daily-seeds`.

No game behaviour change: `Sources/` changes only the UI catalog's shared starting run (catalog output identical before
the rebase) and a doc comment. Showcase scenario: exempt (tests-only and tooling).

Checks: review APPROVE; tester PASS (93 focused tests, `scripts/checks.sh --quick` exit 0); macOS Release build and
muted launch. Delivery runs the merge gate of `merge-goal.sh`, which leaves out the ThreadSanitizer replay; the full
check of `main` runs it.

Unverified: TSan gate and five-seed package runs not repeated after the rebase (delivery covers neither; the full check
of `main` runs the TSan gate); no time saving measured on a quiet machine; the reduced nest matrix passes the
spawn-distance break (other nest tests catch it) and the old matrix was not run against it; no build of each commit on
its own; no screen capture.

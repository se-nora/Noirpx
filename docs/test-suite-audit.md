# Test suite audit

What `scripts/checks.sh --full` costs, which tests Fable judged and with what result, and which speed-ups are built,
rejected or left to follow-up goals.

Every wall figure in this document and in the tables beside it is **loaded, indicative only**: no run was made on a
quiet machine. Summed per-test seconds are not step wall time, because the unit runner runs 8 test processes at once.

## Result in short

- The first round judged 392 tests and 14 script self-tests and kept 330 of the tests. In two rounds 28 test methods
  were deleted (26 package, 2 hosted), 4 more folded into other tests, and the cheaper versions built. Of the 23
  verdicts the first round deferred, 18 are done, 4 overtaken and 1 not done.
- Four more batches (130 tests) are judged and nothing from them is carried out: keep 96, cheaper 13, duplicate 9,
  covered 8, low value 4. Follow-up `test-suite-apply-judged-batches`.
- The last test steps of `--full` run in three lanes, and the ThreadSanitizer build is a step of its own before them.
- `--full` took 3575 s before (baseline run, load not recorded) and 4192 s after (loaded). The two totals cannot be
  compared.
  The half-time target is not judged: the runs it needs (same quiet machine, at least 3 before and 3 after) were not
  made.
- The lane group took 1621 s against about 1766 s for the same steps before, without the TSan build on either side. The
  lanes stay; the size of the saving is UNVERIFIED.

## Data beside this document

| file in `test-suite-audit/` | content |
|---|---|
| `steps.tsv` | every step of `--full` at the measured commit: wall and CPU seconds, lane, whether `--rerun` ran it then (`--rerun` no longer builds the iOS app) |
| `unit-tests.tsv` | every XCTest unit test, ranked, with sampled cause and first-round verdict (CPU per test not measured) |
| `hosted-tests.tsv` | every hosted test, ranked, with first-round verdict |
| `sampled-causes.tsv` | the 83 tests with stack samples and their shares |
| `merge-durations.tsv` | 203 landed merges split into checks, restarts, queueing and waits |
| `fable-batches.tsv` | batch to classes: judged, held, not judged |
| `fable-packet-recipe.md` | how the evidence packets are built and judged |
| `verdicts/` | every verdict received, with every test named |

## The runs and their load

| run | source | commit | date | load | outcome |
|---|---|---|---|---|---|
| baseline | `.goal/baseline/run-1.log` | 0.474.0 | 2026-12-29 09:21 | not recorded | complete, serial, no CPU lines, 3575 s |
| before, call 1 | `.goal/before/call-1/` | ec1edacb0 | 2026-12-30 00:32 | load1 43 to 219, median 124 | waited 2943 s for a heavy slot; cut at the two-hour limit during the run-unit-tests self-test |
| before, call 2 | `.goal/before/` | ec1edacb0 | 2026-12-30 | | got no heavy slot, measured nothing |
| after | `.goal/after/full.log` | c2fc1243e before the rebase (e4b3a9179) | 2026-12-30 | 81.87 before the command, 50.84 after it | `--full`, exit 0, 4192 s |

The `.goal/` paths are scratch files of the goal's worktree and are not committed; the TSV files hold what was taken
from them.

The after run: 5352 XCTest tests passed and 7 skipped, 67 Swift Testing tests, 1151 hosted tests, no failing step.
The command started at about 9:29 and its first step at 10:50:05, so about 81 minutes were queueing for a heavy slot
(the log prints no queue time for this run). The after-run tree still had the shared play of `WandLightDarkCaveTests`,
which was reverted later (see "Speed changes"), so every after figure includes it.

The after run was on e4b3a9179, the tree before the branch was rebased onto a newer `main`; that commit is now
c2fc1243e. The run did not see the changes the rebase brought in from `main`. The branch's own code changes after that
commit are the revert of the shared dark-cave play (e57d5bd18, one test file, suite run focused), a comment in
`scripts/checks.sh` and the `kill_trees` fix below.

A delivery `checks.sh --full` under heavy load then failed in the gate self-test: R1, R2, C1 and S1 reported
"processes still alive". The fix followed: `kill_trees` now reads the process table through libproc when `ps` fails or
times out. The old code, on `main`, silently left a grandchild alive in that case and reported the tree killed. That `ps`
stalled in the failing run is inferred: the survival was reproduced with a stuck `ps`, not observed in the failing log.
S1 is the weakest of the four, inferred from the shared code.

Run on the fix when it was committed: one `sh scripts/test-checks-build-gate.sh` pass (exit 0) in which `ps` did not
stall, narrow stuck-`ps` reproductions, and the `kill_trees` section of the watchdog self-test alone (5 cases ok).

Run on the fix (7e64d0101) after that, all exit 0: `sh scripts/test-hosted-test-watchdog.sh` (37 ok lines),
`sh scripts/test-checks-build-gate.sh` (PASS) and `scripts/checks.sh <worktree> --quick` (1497 s; XCTest 5308 passed and
62 skipped of 5370; Swift Testing 67). Against the old script (48519777c) the self-test cases `kill-trees-missing-ps` and
`kill-trees-stuck-ps` fail, and `kill-trees-no-table` fails only on the missing `error:` line. The logs are
`.goal/after/tester-*.log` and `.goal/after/oldkill/old.log`. The machine was loaded, so these wall times are not timing
evidence. `--full` has not run on the fix. The delivery `--full` that merges it is the run that covers it, and
`merge-goal.sh`'s `--full` is the gate proof for the final tree.

The goal asked for measuring on a quiet machine and not to start while it was loaded. That was not kept: every figure
here was taken under load. The quiet measurement is the goal `test-suite-quiet-timing`.

There is no hosted profile: no per-test CPU time, no stack samples for hosted tests, and no before figure for hosted
tests from the goal's own commit. The hosted "before" column comes from the baseline run.

## Step times

The `--rerun` column and the `--rerun` total describe `--rerun` as it was at the measured commit, where it ran the
steps marked "yes"; `--rerun` no longer builds the iOS app. The baseline and call 1 are before the change, call 1 only
up to where it was cut. "Cores" is the after run's CPU time over its wall time, shown for steps of 5 s or more. The
hosted app is not a child of the shell, so the hosted steps' CPU time leaves it out.

| step | lane after | `--rerun` | baseline wall s | call 1 wall s | call 1 CPU s | after wall s | after CPU s | cores |
|---|---|---|---|---|---|---|---|---|
| warning gate self-test | serial | no | 2 | 6 | 3 | 6 | 3 | 0.5 |
| checks build gate self-test | serial | no | 22 | 130 | 101 | 143 | 135 | 0.9 |
| build mac-debug | serial | yes | 92 | 426 | 586 | 203 | 549 | 2.7 |
| warning gate mac-debug | serial | no | 0 | 0 | 0 | 0 | 0 | - |
| build ios-simulator | serial | yes | 105 | 543 | 776 | 205 | 696 | 3.4 |
| warning gate ios-simulator | serial | no | 0 | 1 | 0 | 0 | 0 | - |
| build package-release | serial | yes | 243 | 589 | 760 | 6 | 4 | 0.7 |
| warning gate package-release | serial | no | 0 | 1 | 0 | 0 | 0 | - |
| test inventory self-test | serial | no | 1 | 4 | 2 | 2 | 2 | - |
| test inventory | serial | yes | 0 | 1 | 0 | 1 | 0 | - |
| unit tests, default and slow tier | serial | yes | 545 | 1930 | 2790 | 1000 | 2408 | 2.4 |
| snapshot churn guard | serial | no | 3 | 9 | 4 | 4 | 3 | - |
| showcase-videos self-test | serial | no | 7 | 31 | 17 | 20 | 17 | 0.8 |
| hosted tests macOS Release build | serial | yes | 198 | not measured | not measured | 108 | 65 | 0.6 |
| headless smoke app build | serial | yes | 164 | not measured | not measured | 219 | 417 | 1.9 |
| phased replay gate build, ThreadSanitizer | serial | no | not measured | not measured | not measured | 632 | 933 | 1.5 |
| memory headroom gate | serial | no | 0 | not measured | not measured | 0 | 0 | - |
| hosted tests macOS Release (all AppleHostTests) | hosted | no | 847 | not measured | not measured | 1051 | 57 | - |
| phased replay gate, ThreadSanitizer | hosted | no | 807 | not measured | not measured | 569 | 472 | 0.8 |
| run-unit-tests self-test | runner-self-test | no | 232 | not measured | not measured | 558 | 207 | 0.4 |
| diagnose-goal-queue self-test | script-self-tests | no | 14 | not measured | not measured | 11 | 7 | 0.6 |
| hosted-test-watchdog self-test | script-self-tests | no | 218 | not measured | not measured | 247 | 20 | 0.1 |
| memory-headroom-gate self-test | script-self-tests | no | 8 | not measured | not measured | 33 | 9 | 0.3 |
| footprint-run self-test | script-self-tests | no | 46 | not measured | not measured | 56 | 6 | 0.1 |
| measure-audio-sink-cost self-test | script-self-tests | no | 6 | not measured | not measured | 14 | 6 | 0.4 |
| bundle-music-assets self-test | script-self-tests | no | 0 | not measured | not measured | 4 | 1 | - |
| bundle-sfx-assets self-test | script-self-tests | no | 2 | not measured | not measured | 8 | 3 | 0.4 |
| bundle audio origin self-test | script-self-tests | no | 1 | not measured | not measured | 9 | 3 | 0.3 |
| legacy-input self-test | script-self-tests | no | 0 | not measured | not measured | 9 | 3 | 0.3 |
| replay-gate | serial | no | 0 | not measured | not measured | 0 | 0 | - |
| bundle audio origin | serial | no | 0 | not measured | not measured | 1 | 0 | - |
| headless smoke | serial | no | 5 | not measured | not measured | 6 | 5 | 0.8 |
| simcore-layout | serial | yes | 3 | not measured | not measured | 9 | 7 | 0.8 |
| edit-convention | serial | yes | 0 | not measured | not measured | 0 | 0 | - |
| legacy-input | serial | yes | 3 | not measured | not measured | 5 | 4 | 0.8 |
| test counts | serial | no | 1 | not measured | not measured | 0 | 0 | - |
| total --full | - | - | 3575 | not measured | not measured | 4192 | not measured | - |
| total --rerun (derived: sum of its steps in a --full run, not a --rerun run) | - | - | 1353 | not measured | not measured | 1756 | not measured | - |

Notes on the figures:

- Baseline ThreadSanitizer step: 807 s including its build (about 395 s, from the goal's spec; source log not kept). The
  lane comparison stays "lower" for any baseline build under about 540 s. After, the build is its own step (632 s,
  whether it was cold or warm is not established) and the tests take 569 s.
- `build package-release` took 6 s in the after run because the build directory was warm; 243 s in the baseline.
- The checks build gate self-test grew from 22 s (baseline) to 143 s (after). It has new lane cases (L1 to L6, N5);
  call 1, on an older version of it, took 130 s under heavier load.
- The `--rerun` total is derived: the sum of its steps inside a `--full` run, not a `--rerun` run.

## Where the time goes

After run, in step order:

| part | wall s (loaded) |
|---|---|
| builds after the first self-tests (mac 203, iOS 205, package 6, hosted tests 108, smoke app 219, TSan 632) | 1373 |
| unit tests, default and slow tier | 1000 |
| lane group (hosted and TSan tests, the two self-test lanes) | 1621 |
| everything else | 198 |
| total | 4192 |

### What the unit tests spend their time on

Stack samples (1 s every 10 s) during the unit step of call 1: 188 sample files, 29 not attributable to a test.
83 tests were sampled. They cover 9001.8 of 13866.9 summed per-test seconds, **64.9%**. The goal asked for 80%; that
was not reached. The rest is "not sampled".

| cause | summed per-test s (call 1, loaded) | share of all |
|---|---|---|
| world generation | 4644.9 | 33.5% |
| save encode, decode, digest | 3228.0 | 23.3% |
| simulation stepping | 595 | 4.3% |
| render and capture | 381.5 | 2.8% |
| other test code | 152.5 | 1.1% |
| not sampled | 4865 | 35.1% |

### The slowest unit tests

The 30 slowest of call 1, in summed per-test seconds; all rows are in `unit-tests.tsv`. The verdict column of this and
the next table gives each test's state now; "recorded" is a verdict that is not carried out (see "Recorded and not
carried out").

| test | call 1 s | baseline s | after s | sampled cause | verdict |
|---|---|---|---|---|---|
| `BossArenaGenerationTests/testPlacementSucceedsOnThreeHundredSeeds` | 909.621 | 291.252 | 561.411 | world generation 100% (15 sample files) | covered, overtaken: the test no longer exists |
| `NestPlacementTests/testFullMatrixOneToFiveValidNests` | 793.501 | 166.908 | 358.487 | world generation 100% (10 sample files) | cheaper, done |
| `IncrementalSnapshotTests/testDirtyChunkPrecisionSlowTier` | 625.067 | 148.357 | 300.018 | save encode, decode, digest 97%; world generation 3% (7 sample files) | cheaper, recorded |
| `GeneratedRangedCreatureTests/testGeneratedCaveRunsPlaceRangedKindsFromLevelThree` | 605.085 | 141.472 | 321.218 | world generation 99%; simulation stepping 1% (8 sample files) | cheaper, recorded |
| `CreatureRosterBreadthTests/testCaveRunSamplePlacesEveryRosteredSpeciesButTheListedGaps` | 558.465 | 141.633 | 316.947 | world generation 100% (7 sample files) | cheaper, overtaken: the test no longer exists |
| `StreamedRunSaveResumeTests/testResumeMatchesUninterruptedRun` | 516.111 | 177.751 | 340.639 | save encode, decode, digest 97%; simulation stepping 3%; world generation 1% (15 sample files) | cheaper, recorded |
| `ScenarioCaptureTests/testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint` | 326.748 | 128.561 | 107.147 | render and capture 58%; save encode, decode, digest 27%; world generation 14%; other test code 0% (4 sample files) | cheaper, done |
| `StreamedPregenerationTests/testOffOnAndDelayedRunsMatchEveryStep` | 306.892 | 79.039 | 176.381 | save encode, decode, digest 84%; world generation 10%; simulation stepping 5%; other test code 1% (3 sample files) | cheaper, done |
| `StreamedWorldSlowTests/testFullDescentMeetsCeilingsAndTickBudget` | 203.840 | 64.660 | 123.028 | simulation stepping 91%; world generation 7%; other test code 1% (3 sample files) | keep, kept |
| `BossArenaGenerationTests/testArenaKeepsTheSpawnShaftOnEnclosedSeeds` | 181.422 | 77.247 | 128.673 | world generation 100% (2 sample files) | cheaper, overtaken: the test no longer exists |
| `StreamedRunBodySplashTests/testEntryThrowsExactlyOnceFromEveryHeight` | 178.453 | 42.477 | 64.005 | simulation stepping 74%; world generation 26%; other test code 0% (3 sample files) | cheaper, not done: generation is not the cost |
| `DebrisSaveTests/testStreamedRunResumeMatchesUninterrupted` | 173.894 | 61.589 | 58.259 | save encode, decode, digest 99%; simulation stepping 1% (2 sample files) | not judged |
| `StreamedFallDeathTests/testTwoFreshRunnersEndEqual` | 172.433 | 73.530 | 8.917 | save encode, decode, digest 90%; simulation stepping 7%; world generation 3% (2 sample files) | cheaper, done |
| `StreamedWorldPrioritySlowTests/testPriorityReplayDigestsEqualEveryTick` | 171.432 | 51.259 | deleted | save encode, decode, digest 79%; world generation 21%; simulation stepping 0% (1 sample files) | covered, done |
| `CreatureRelationsSaveTests/testEveryTickOfAFightStaysSavable` | 163.384 | 52.204 | 145.889 | world generation 66%; save encode, decode, digest 32%; simulation stepping 2% (2 sample files) | not judged |
| `BossRunTests/testFightIsTheSameForEveryWorkerCount` | 156.996 | 82.539 | 118.373 | save encode, decode, digest 52%; world generation 46%; simulation stepping 2%; other test code 0% (3 sample files) | not judged |
| `SaveResumeTests/testFullRunResumeDeterministic` | 142.974 | 37.452 | 48.367 | save encode, decode, digest 88%; world generation 12% (1 sample files) | not judged |
| `CaveRunLevelTransitionTests/testReachabilityMeasurement` | 135.525 | 50.204 | 67.123 | world generation 100% (2 sample files) | not judged |
| `StreamedFallThenHazardTests/testTwoFreshRunnersEndEqual` | 135.102 | 60.068 | 8.015 | save encode, decode, digest 98%; simulation stepping 2%; world generation 0% (2 sample files) | cheaper, done |
| `CreatureRosterBreadthTests/testSameSeedRunsMatchAtEveryLevel` | 134.412 | 45.342 | 67.057 | world generation 100% (2 sample files) | cheaper, done |
| `HeadlessWatchdogTests/testTenThousandTicksFireOverOilCompletes` | 126.374 | 38.241 | 79.233 | simulation stepping 100% (1 sample files) | not judged |
| `StreamedBandBoundaryTests/testTwoFreshRunnersEndEqual` | 121.980 | 39.950 | deleted | save encode, decode, digest 96%; simulation stepping 4% (1 sample files) | covered, done |
| `StreamedWorldSlowTests/testDifferentPocketMaterialsAreNeverAdjacent` | 109.412 | 32.704 | 27.469 | world generation 100% (1 sample files) | cheaper, done |
| `StreamedSanctuaryCrossingTests/testTwoFreshRunnersEndEqual` | 104.851 | 41.408 | deleted | save encode, decode, digest 77%; world generation 20%; simulation stepping 2% (1 sample files) | covered, done |
| `CaveWorldGenTests/testDeterminismMatrix` | 104.767 | 31.164 | 42.120 | not sampled | covered, recorded |
| `StreamedRunBodySplashTests/testReplayMatchesAfterSaveBetweenQueueAndApply` | 103.946 | 23.832 | 43.964 | save encode, decode, digest 92%; simulation stepping 8% (1 sample files) | keep, kept |
| `IncrementalSnapshotTests/testDigestInvarianceSlowTier` | 89.070 | 20.806 | 57.329 | save encode, decode, digest 100% (1 sample files) | cheaper, recorded |
| `StreamedCreaturesTests/testSettledSkipMatchesFullPassOverScriptedRunTicks` | 88.218 | 13.758 | 50.578 | not sampled | keep, kept |
| `ParityTest/testRasterizeParityMultiTick` | 85.336 | 12.781 | 22.882 | render and capture 76%; other test code 24%; world generation 0% (1 sample files) | not judged |
| `CaveWorldGenTests/testSpawnContractMatrix` | 77.974 | 24.912 | 19.717 | not sampled | cheaper, recorded |

### The slowest hosted tests

The 15 slowest of the baseline run; all rows are in `hosted-tests.tsv`. Hosted tests run one at a time in one process.

| test | baseline s | after s | verdict |
|---|---|---|---|
| `LevelCompleteTransitionTests/testDigToExitFromEveryHeightAboveTheBand` | 115.728 | 161.093 | cheaper, done (now `testDigToExitFromHeightsAboveTheBand`) |
| `LevelCompleteTransitionTests/testDigToExitReachesTheSanctuaryWhateverTickItDigsOn` | 35.612 | 50.301 | cheaper, done |
| `HeadlessStateRouteTests/testRouteGroup5` | 24.748 | 25.943 | keep, kept (assertions added after dig-to-exit) |
| `HeadlessStateRouteTests/testRouteGroup2` | 24.267 | 26.132 | keep, kept (assertions added after dig-to-exit) |
| `SimulationWorkerInputTests/testQueueAndSnapshotNeverApplyOneActionTwice` | 19.835 | 26.405 | not judged |
| `HeadlessStateRouteTests/testRouteGroup1` | 16.761 | 20.611 | keep, kept (assertions added after dig-to-exit) |
| `HeadlessStateRouteTests/testRouteGroup3` | 15.529 | 16.948 | keep, kept (assertions added after dig-to-exit) |
| `HeadlessStateRouteTests/testRouteGroup6` | 14.327 | 14.905 | keep, kept (assertions added after dig-to-exit) |
| `HeadlessStateRouteTests/testRouteGroup4` | 14.148 | 15.208 | keep, kept (assertions added after dig-to-exit) |
| `HostPhasedScheduleTests/testOneAndFourWorkersPublishIdenticalSnapshots` | 13.691 | 17.850 | not judged |
| `HeadlessStateRouteTests/testRouteGroup8` | 10.231 | 10.617 | keep, kept (assertions added after dig-to-exit) |
| `LevelCompleteTransitionTests/testExitShaftEndsWithItsRunGeneration` | 8.899 | 11.338 | keep, kept |
| `HeadlessStateRouteTests/testRouteGroup0` | 8.132 | 11.011 | keep, kept (assertions added after dig-to-exit) |
| `HeadlessStateRouteTests/testRouteGroup7` | 7.714 | 8.098 | keep, kept (assertions added after dig-to-exit) |
| `AudioEngineTests/testMusicAndEffectsAreAudibleAfterResume` | 6.919 | 6.919 | not judged |

### How long merges take

From the loop's run log, 203 landed merges, 2026-12-14 to 2026-12-30. Most rows lack some of the figures, so each share
has its own row count.

| part | rows with a figure | share of those rows' elapsed time |
|---|---|---|
| checks | 9 | 59% |
| restarts | 13 | 14% |
| queueing for a heavy slot | 196 | 7% |
| waiting on the merge stack | 203 | 0% |
| between calls | 9 | 4% |

The 9 merges with every figure known (86,594 s together, median 7,613 s):

| part | share | median s |
|---|---|---|
| checks | 58.7% | 5095 |
| restarts | 11.2% | 226 |
| queueing for a heavy slot | 23.2% | 708 |
| waiting on the merge stack | 3.1% | 0 |
| between calls | 3.9% | 29 |

## Solutions compared

The options of the goal's Scope 3. "Calculated" figures come from step times; "estimate" from the verdict reports.

| option | saving | risk | decision |
|---|---|---|---|
| (a) prunings and cheaper versions | first round, deleted: 271.2 summed per-test s (baseline). Cheaper: 352.8 to 158.1 summed per-test s, although the whole suite's summed per-test seconds rose from 4208.0 to 7696.9. Not wall time of a step. Second round: times per test under "Deferred verdicts" | less is caught in the places listed under "Cheaper versions that check less" | built; the 23 verdicts the first round deferred are closed (18 done, 4 overtaken, 1 not done) |
| (b) splitting the very long tests | unknown. The unit step cannot be shorter than its longest test (291 s baseline, 561 s after, both the 300-seed arena sweep, which no longer exists); hosted tests run one at a time, so splitting saves nothing there | none known | not built. Whether to split the hosted tests is decided in `test-suite-quiet-timing` |
| (c) running independent steps at the same time: test lanes | calculated at most 939 s with three separate lanes; at most 527 s as built, with the TSan tests behind the hosted tests in one lane. Derived: about 145 s; size UNVERIFIED | lanes compete for cores; a process of a stopped lane can survive (see "Lanes") | built |
| (c) overlapping the builds | unknown; the builds took 1197 s (baseline, with about 395 s of TSan build, from the goal's spec; source log not kept) and 1373 s (after) | builds compete for cores and memory | not built; follow-up `test-suite-overlapping-builds` |
| (d) hosted tests in several host processes, or moved to package tests | unmeasured | the watchdog stops every process under one host path; each host needs about 2 GB; `Package.swift` and the Xcode project are held by other work | not built. Whether to split or move the hosted tests is decided in `test-suite-quiet-timing`, from step times |
| (d) `starting-run-cache-hosted` (existing goal) | hosted tests 1343 s to 667 s in one loaded prototype run (586 to 82 worlds generated, 505 cache hits, 1131 tests) | see that goal | stays its own goal |
| (e) TSan build with the other builds | none by itself (the build is no faster; it moves out of the lanes) | none known | built |
| (e) TSan tests split into shards | 0 s if the TSan tests had a lane beside the hosted tests; as built they run behind them, where the effect is unmeasured | more TSan processes at once need more memory | rejected on the three-lane layout |
| (e) building only `SimulationCoreTests` for TSan | unmeasured (the build was about 395 s in the baseline, from the goal's spec; source log not kept) | the filter must still find the same 8 tests | follow-up `test-suite-overlapping-builds` |
| (e) a smaller TSan replay | about 64 s estimate (a sparse digest schedule in one test) | the thread-safety proof sees fewer digests | done in the second round ("Take pregeneration digests at the same steps in both tiers"); the gate passed with it |
| (e) building the TSan replay incrementally | not evaluated; no figure | not evaluated | not evaluated, not built |
| (f) a self-test only when its scripts changed | up to 527 s serial, near 0 s with lanes: the self-test lanes (558 s and 391 s) end before the hosted lane (1620 s) | a skipped self-test misses a change it does not list | not built: an exception to the gate rule, and it would save nearly nothing now. `checks.sh --affected` and `--quick` leave self-tests out by what the change reaches (`scripts/affected-checks.py`, README "Build and test") |
| parallel cases inside the two long self-tests | 0 s in `--full` while the hosted lane is longer than them | timing cases disturb each other | not built |
| (g) reusing the testable app for the smoke test | 164 s (baseline step) | loses the check of the plain Release build | rejected |

`swiftpm-run-file-cache` (merged in 0.479.4) is the earlier speed-up of the unit step: it runs the tests skipped in the
previous run alone and first. It was kept by an owner waiver although its keep rule was missed (-296, -941 and +555 s
against main in three comparisons; slow-tier medians 1435 s on main and 1139 s with it, indicated but not confirmed).
It gains only when the timings file marks skipped tests that now run, as a slow-tier run after a quick run does, not
`--full` after `--full`. It changes no test, so it does not change the verdicts or counts here.

## Lanes

`--full` runs, after all builds and the memory headroom gate, three lanes at once: `hosted` (hosted tests, then the
ThreadSanitizer replay tests), `runner-self-test` and `script-self-tests`. `--scripts` runs the last two. A failing lane
stops the others, is printed last and gives the exit code. Each lane has a process group of its own;
`scripts/stop-lanes.py` stops the lanes, also on SIGINT, SIGHUP and SIGTERM, sent to `checks.sh` alone or to its
process group. Cases L1 to L11 in `scripts/test-checks-build-gate.sh` check this. The after log shows all three
lanes running at once ("lanes running: lane hosted, lane runner-self-test, lane script-self-tests"): they started at
11:32:35 and 11:32:36, the hosted tests ended at 11:50:06 and the TSan tests at 11:59:35.

The TSan tests run behind the hosted tests, not beside them, because the peak memory of the TSan test process was never
measured. The memory headroom gate asks for 2190 MB, from the hosted tests' peak alone.

SIGTERM to the process group of `checks.sh` followed by SIGKILL of it (the loop's `main-check.py` does this after
10 s): `stop-lanes.py` has left that group as it started, so it finishes the grace and the kill without `checks.sh`, up
to the grace (35 s) and a few seconds after `checks.sh` is gone. Case L11 checks this.

Limits: a process that has left its lane's group and loses its parent between two reads of the process table (every 2 s
while the lanes run, every 0.5 s during the stop) is not found. A lane that no read saw while `checks.sh` lived is left
alone once `checks.sh` is gone. Without a process table only the lanes' groups are ended, and `stop-lanes.py` reports an
error. SIGKILL of the group before `stop-lanes.py` has left it (while the shell's trap and Python start), and SIGKILL of
`checks.sh` or its group with no signal before it, leave the lanes running.

Lanes that shared the group of `checks.sh` once left three fake processes alive after SIGTERM to that group, under load.
Cases L7 and L8 bring processes into that position without load: they ignore SIGTERM and no read of the table saw their
parent link. That the sighting came about this way is inferred, not shown.

ThreadSanitizer: same flags and the same tests as before. The baseline and after logs both print "8 replay tests, 24
trace lines, PhasedSchedule and StreamedPregeneration suites passed, 0 ThreadSanitizer warnings". After the separate
build step, the test step's log shows no compile or link line.

### The lane comparison

The rule: compare the lane group's wall in the after run with the sum of the same steps before, minus the verdict
savings on those steps. Lower: keep the lanes. Not lower with after load at most 1.5 times the before load: revert.
Not lower with higher load: keep, saving UNVERIFIED.

| figure | s |
|---|---|
| lane group wall, after (11:32:35 to the end of the last lane) | 1621 |
| lane sums, after: hosted 1620, runner-self-test 558, script-self-tests 391; added up | 2569 |
| TSan step before (baseline) | 807, of which about 395 build |
| the same steps before, without the TSan build: hosted 847 + TSan tests 412 + runner self-test 232 + other self-tests 295 | 1786 |
| verdict savings on those steps (estimates: watchdog case about 7.5, two HeadlessHost changes 6 and 1.5, one hosted deletion 4.4) | about 20 |
| before, minus verdict savings | about 1766 |
| TSan build, a serial step in both runs: before, after | about 395, 632 |

The product owner's ruling: compare tests with tests, leaving the TSan build out of both sides, and judge the TSan build
commit (fa9fc870b) with the lanes. 1621 s is lower than about 1766 s: **lower, keep; size UNVERIFIED**. The lanes are
kept and nothing is reverted. `test-suite-quiet-timing` measures the saving on a quiet machine and removes the lanes if
there is no gain.

Cross-check: the two self-test lanes ended by about 11:42 and the TSan tests started at 11:50:06, so the TSan tests never
overlapped another lane. The overlapping part took 1051 s against 847 + 232 + 295 = 1374 s before, about 1354 s after
verdict savings: about 300 s lower even if the whole hosted slowdown is blamed on the lanes.

With the TSan build counted on both sides it is 2253 s against about 2160 s; the build's extra 237 s explains this.

Lane savings and verdict savings are separate:

- Lane saving from before step times: about 145 s, loaded, indicative only, size UNVERIFIED.
- Lane saving inside the after run (lane sums 2569 minus lane wall 1621): 948 s. Lanes slow each other, which inflates
  the lane sums, so this overstates the saving.
- Verdict savings: see the next sections, in summed per-test seconds.

## Speed changes, commit by commit

Per-test figures are baseline to after, in summed per-test seconds. The whole suite's summed per-test seconds rose from
4208.0 to 7696.9 between the two runs (contention), so a figure that did not fall does not by itself prove no saving.

In this table and in "The lane comparison", 22f55d554 and e57d5bd18 are ids on the rebased branch and every other commit
id is from before the rebase, so find those commits by their subjects.

| commit | change | saving | how it was found |
|---|---|---|---|
| fa9fc870b | TSan build with the other builds | none by itself; prerequisite of the lanes, judged with them | |
| 59c5c0aa7 | test lanes | about 145 s, loaded, indicative only; size UNVERIFIED | the lane comparison above |
| 51b7b4ef6 | two signal cases of L3 on the script lanes | no time measured. Counted: each of the 2 cases has 7 `run_step` steps before its lanes instead of 17, no fake build call before the lanes (was 5) and no `warning-gate.py` run (was 3) | counted from the `--scripts` and `--full` steps in `scripts/checks.sh` and the self-test's fakes |
| 1f69129b7 | six broken goal files checked in one run | 5 of 8 diagnostic runs and 5 of 7 tree copies; step 14 to 11 s | counted; baseline and after step times |
| 50fb99af5 | no-post-mortem case on a run already made | one host start, about 7 to 8 s | estimate |
| eee9ba546 | fall death digests compared after the run | 73.5 to 8.9 s | per test |
| 801b81d07 | fall-then-hazard digests compared after the run | 60.1 to 8.0 s | per test |
| 53c1b60e3 | 320x180 render for one scenario per run kind | 128.6 to 107.1 s | per test |
| db5c5d7bf | one sample per case in the gate's lighting benchmarks | 22.9 to 3.9 s and 10.5 to 4.7 s | per test |
| 425fef745 | patrol and gold digests compared after the run | 15.7 to 3.3 s and 11.1 to 2.2 s | per test |
| 5a3fbaf2f | lava lighting compared on sampled frames | 9.1 to 6.3 s | per test |
| 22f55d554 | lit-frame test stops after frame 20 (its other part, one play per class, was reverted in e57d5bd18) | lit-frame test 2.1 to 1.5 s | per test |
| 51fd94cb5 | lower lava-band seeds no longer replayed | 1.1 to 0.5 s | per test |
| 76bbd1034 | UI catalog built once in one test | 1 `UICatalog.entries()` build instead of 2 (one per entry name). No time saving shown: 6.6 to 8.6 s | builds counted from the test source; per test |
| edb10274e | CaptureComparison launched once | 2.0 to 1.6 s | per test |
| b631e13ec, b73e11808, 20161e3df, 6edbb9637, d439e28da, 9096c9ed0, 6761c40df | deletions | see "Deleted tests" | baseline times |
| b3d2e5317 | fixed 1500 ms wait dropped from the pointer test | about 1.5 s; per test 2.4 to 0.9 s | estimate and per test |
| 579502fdb | four brush outline tests start without the cave-run settle | about 6 s; per test 3.9 to 3.0, 3.4 to 2.1, 3.2 to 2.0, 3.1 to 1.9 s | estimate and per test |

About 22f55d554: it also made the three tests of the moments share one play through a static property. That part saved
nothing and was reverted in e57d5bd18. A static lives in one test process, and the unit runner packs tests into
processes of at most 3 s of estimated time: replaying its packing over the whole test list, with the timings of either
run, puts the three in three different processes, in quick and full runs alike (the class has no run tiers). Each took
3.3 to 3.7 s in the after run, and a focused run before the revert, with the after-run timings, ran the four tests of
the class in four processes, the three taking 4.7 to 4.8 s each. A filtered run with no timing file would pack them
together, but the checks do not run that way. The other two changes that do work once (the UI catalog and the
CaptureComparison launch) share it inside one test method, so one process always has it.

## Test counts

First round:

| count | tests |
|---|---|
| XCTest unit tests, call 1 on ec1edacb0 (5373 run and 7 skipped) | 5380 |
| package test methods deleted | -21 |
| added | 0 |
| XCTest unit tests, after (5352 passed and 7 skipped) | 5359 |
| Swift Testing tests, before and after | 67 |
| hosted tests at the merge base (counted as test methods; no gate run there) | 1152 |
| hosted test methods deleted | -1 |
| hosted tests, after | 1151 |

Call 1 ran on ec1edacb0. The after run was based on b490c6231, the merge base before the branch was rebased. The
package tests (`Tests/`) do not differ between those two commits. The hosted tests (`AppleHostTests/`) differ in two
files: b490c6231 has two more test methods in `SoundCatalogTests.swift` and another golden hash in
`AudioDeterministicGoldenTests.swift`. The baseline run, on an older commit, reported 5313 XCTest and 7 skipped and
1148 hosted tests. Counted from git, the branch removes 23 test method names and renames 2 of them:

- `ScenarioCaptureLightingTests` ...OnEveryFrame is now ...OnSampledFrames;
- `StreamedLavaBandTests/testSeedIsTheFirstWhoseWidestCameraShowsLavaUnhurt` is now `testWidestCameraShowsLavaUnhurt`.

`Tests/skip-list.tsv` is unchanged and the test inventory check passes (34 files, 51 skip points).
The first round's branch changed nothing under `Sources/` or `Tests/ScenarioFingerprints`, and no file of the
`boss-arena-daily-seeds` held list (205 entries).

Second round (before - deleted - merged + added = after):

| count | tests |
|---|---|
| XCTest unit tests, on the branch's base | 5681 |
| test methods deleted | -5 |
| test methods merged into another (1 streamed run, 3 wand light) | -4 |
| added (the merged wand light test) | +1 |
| XCTest unit tests, on the branch | 5673 |
| Swift Testing tests, before and after | 65 |
| hosted test methods on the branch's base | 1174 |
| hosted test methods deleted | -1 |
| hosted test methods on the branch | 1173 |

The package counts are from the test list (5746 before, 5738 after), taken before the branch was rebased onto a newer
`main`; the hosted counts are test methods counted on that newer base. One hosted test is renamed. This round changes
two files under `Sources/` (`HUDRender/UICatalog.swift`, and a doc comment in `StreamedLavaBand.swift`) and none under
`Tests/ScenarioFingerprints`.

## Script self-tests: assertions moved or changed

All self-tests still run in `--full` and passed in the after run; what ran on the later `kill_trees` fix is stated with
the runs above. No time limit was raised.

- `test-diagnose-goal-queue.sh`, Tests 2 to 7: one broken tree and one run. One "diagnostic should exit 0 always
  (broken tree)" replaces six. The same messages are asserted ("unknown dependency", "does not match folder",
  "duplicate id", "dependency cycle"); tests 6 and 7 are stricter ("test-malformed.md: unterminated frontmatter",
  "test-empty.md: missing frontmatter").
- `test-hosted-test-watchdog.sh`: `no_post_mortem()` moved up; `no_post_mortem profile-killed` added; the run
  `expect_rc post-mortem-killed 65 --first-test-bound 90` with its `no_post_mortem` and `no_survivors` removed (the
  profile-killed run already asserts exit 65 and no survivors).
- `test-hosted-test-watchdog.sh`, with the `kill_trees` fix: `kill-trees-missing-ps` asserted the group-only fallback
  (returns within 5 s, the root in the result, the root's process group gone). It now asserts that the whole tree is
  killed without `ps`: within 5 s, root, child and grandchild in the result, child and grandchild gone, and a `note:`
  line. Its three old assertions moved to the new case `kill-trees-no-table` (neither reader works), which also requires
  the `error:` line. `kill-trees-stuck-ps` is new: a `ps` that never answers, with the same tree and `note:` assertions,
  within `KILL_TREES_SECONDS` plus 3 s. The checks common to all `kill_trees` cases (root killed, no survivors) are
  unchanged.
- `test-memory-headroom-gate.sh`, wiring check: "gate directly follows hosted tests macOS Release build" is now "gate
  directly follows the last build step (--tsan-build)" and "gate follows the hosted build step". "Gate runs exactly
  once", "directly precedes hosted tests" and "not in quick, scripts or ios" stay.
- `test-checks-build-gate.sh`: stubs keep `stop-lanes.py`; the fake grandchild uses `setsid` instead of `setpgid`; two
  assertions moved from R2 to L1 ("the hosted tests did not run under a heavy slot mark", "the hosted tests did not run
  testable from DerivedData/mac-release-testable"); the every-self-test check reads the lanes and N4 also fails when a
  lane is missing from `--scripts`; new cases L1 to L6 and N5; L3's SIGINT and SIGHUP cases run on the `--scripts`
  lanes, both SIGTERM cases stay on `--full`; the header's "about 25 s" is gone.
- `LightingBenchmarkTests`: in the gate run (`NOIRPX_BENCHMARK_GATE=1`) one sample and no warm-up; a run by hand keeps
  the full samples.

## Verdicts

The verdicts were carried out in two rounds: the first by goal `test-suite-profile-and-prune`, the second, which closes
what the first deferred, by `test-suite-fable-verdicts`.

- First round: every suite touched up to the after run passes in it (one opt-in test, `testEmitterMergePictures`, is
  skipped), and `WandLightDarkCaveTests` passes in a focused run after its shared play was reverted. The code changes
  since then are that revert (e57d5bd18), a comment in `scripts/checks.sh` and the `kill_trees` fix; what ran on the fix,
  and what did not, is stated with the runs above.
- Second round: the slow tier of ten package suites (seven in `SimulationCore`, `UICatalogTests` and `BossBarTests` in
  `HUDRender`, `WandLightDarkCaveTests` in `SandboxScenarios`) passed on each of the five daily seeds and the TSan gate
  passed, both before the branch was rebased. The changed hosted classes passed.

The gate proof for the second round's final tree is the merge gate of `merge-goal.sh`, which leaves out the
ThreadSanitizer replay and the iOS Simulator build, and then the full check of `main`, which runs both.

Every verdict is a Fable subagent's, given on evidence without the pass's opinion. The pass adds no opinion of its own
on any test. Statuses: **kept**, **done** (carried out), **overtaken** (other work removed the test first), **not done**
(with why). The reports, with their exact actions and proofs, are in `test-suite-audit/verdicts/`;
`verdicts/worldgen-1.md` holds the trial batch and, below it, its second judgement. Times are baseline per-test seconds.

The first round's 392 verdicts, with each test's state now (`unit-tests.tsv` and `hosted-tests.tsv` record the state
after the first round):

| verdict | status | tests | baseline s |
|---|---|---|---|
| keep | kept | 330 | 725.0 |
| cheaper | done | 32 | 885.7 |
| cheaper | overtaken | 2 | 218.8 |
| cheaper | not done | 1 | 42.5 |
| covered | done | 23 | 286.8 |
| covered | overtaken | 1 | 291.3 |
| duplicate | done | 1 | 1.7 |
| duplicate | overtaken | 1 | 0.0 |
| low value | done | 1 | 0.0 |

The H2 hosted test was first judged "cheaper" and then, on a second look, "covered"
(`verdicts/h2-rejudgement.md`).

### Deleted tests

Each deletion of the first round is a `covered` verdict. Break switches were temporary and never committed; line numbers are in the
final test files. "Fingerprint test" is
`ScenarioFingerprintTests/testCommittedFingerprintsMatchEveryCatalogScenario`; "render test" is
`ScenarioCaptureTests/testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint`.

| deleted test | baseline s | Fable's reason | covering test | break | assertion that failed | no longer caught |
|---|---|---|---|---|---|---|
| `GuideCorridorDescentTests/testTwoFreshRunnersEndEqual` | 20.5 | covered by the fingerprint and render tests: same end state, across processes | fingerprint test | runner seed made random | `ScenarioFingerprintTests.swift:21` | the tick of the first divergence; character fields other than position at the end |
| `StreamedBandBoundaryTests/testTwoFreshRunnersEndEqual` | 40.0 | same | fingerprint test | same | `ScenarioFingerprintTests.swift:21` | same |
| `StreamedBiomeTransitionTests/testTwoFreshRunnersEndEqual` | 27.7 | same | fingerprint test | same | `ScenarioFingerprintTests.swift:21` | same |
| `StreamedLavaBandTests/testTwoFreshRunnersEndEqual` | 27.6 | same | fingerprint test | same | `ScenarioFingerprintTests.swift:21` | same |
| `StreamedLitBackgroundTests/testTwoFreshRunnersEndEqual` | 15.1 | same | fingerprint test | same | `ScenarioFingerprintTests.swift:21` | same |
| `StreamedSanctuaryCrossingTests/testTwoFreshRunnersEndEqual` | 41.4 | same | fingerprint test | same | `ScenarioFingerprintTests.swift:21` | same |
| `StreamedTerritoryAggroScenarioTests/testTwoFreshRunnersEndEqual` | 9.6 | covered by the fingerprint test, the band replay and the streamed runner tests | those three | a creature tick skips a living creature at random | fingerprint line 21; `StreamedRunReplayTests.swift:143`, `:145`; `StreamedSandboxRunnerTests.swift:45`, `:46` | the tick of the first divergence; debris and used sanctuaries equality |
| `StreamedCreatureEncounterTests/testTwoFreshRunnersEndEqual` | 8.4 | same | those three | same | same lines | same |
| `StreamedRangedCreatureShotTests/testTwoFreshRunnersEndEqual` | 7.6 | same | those three | same | same lines | same |
| `StreamedWorldPrioritySlowTests/testPriorityReplayDigestsEqualEveryTick` | 51.3 | covered by the default-tier priority replay | `StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick` | phased worker's random state depends on the iteration number | `StreamedWorldPriorityReplayTests.swift:121` "workers 2 diverge from workers 1 at index 16, tick 16" | a cell difference between worker counts that heals within 16 ticks with no dirty, random or report change |
| `SandboxRunnerTests/testEveryCatalogScenarioReplaysIdentically` | 11.3 | its compared fields are fingerprint inputs | fingerprint and render tests; same-process replay in `AudioEngineFoundationTests` and `CreatureFactionBrawlTests` | a creature tick skips a living creature at random | `ScenarioFingerprintTests.swift:21` (27 scenarios), `ScenarioCaptureTests.swift:383`, `AudioEngineFoundationTests.swift:129`, `CreatureFactionBrawlTests.swift:92` | character fields other than position, and "a run changes the world" |
| `StreamedFallDeathTests/testEveryCapturedFollowViewIsResident` | 2.1 | the render test asserts no frame has unloaded chunks for any streamed scenario | render test | resident chunk list empty | `ScenarioCaptureTests.swift:384` | nothing known |
| `StreamedBandBoundaryTests/testEveryCapturedFollowViewIsResident` | 1.0 | same | render test | same | `:384` | nothing known |
| `StreamedSanctuaryCrossingTests/testEveryCapturedFollowViewIsResident` | 0.4 | same | render test | same | `:384` | nothing known |
| `StreamedLavaBandTests/testEveryCapturedFollowViewIsResident` | 0.5 | same | render test | same | `:384` | nothing known |
| `StreamedBiomeTransitionTests/testEveryCapturedFollowViewIsResident` | 0.3 | same | render test | same | `:384` | nothing known |
| `GuideCorridorDescentTests/testEveryCapturedFollowViewIsResident` | 0.5 | same | render test | same | `:384`, `:389` | nothing known |
| `StreamedLitBackgroundTests/testEveryCapturedFollowViewIsResident` | 0.7 | same | render test | same | `:384` | nothing known |
| `StreamedTerritoryPatrolScenarioTests/testEveryCapturedFollowViewIsResident` | 0.5 | same | render test | same | `:384` | nothing known |
| `StreamedGoldPickupTests/testEveryCapturedFollowViewIsResident` | 0.3 | same | render test | same | `:384` | nothing known |
| `StreamedFallThenHazardTests/testFingerprintIsRecorded` | 0.0 | the fingerprint test reads the file for every catalog id | fingerprint test | its fingerprint file moved aside | `ScenarioFingerprintTests.swift:21` | nothing |
| `HeadlessHostTests/testDigToExitBlocksUntilTheSanctuary` (hosted) | 4.4 | the five sanctuary routes run the same dig-to-exit | `HeadlessStateRouteTests/testRouteGroup0` to `9`, with two added assertions: groups 1 to 5 (the five sanctuary routes) cover the dig break, all ten cover the screen-reply break | dig-to-exit returns before the dig is watched; `state` replies the wrong screen | `HeadlessStateRouteTests.swift:218` and `:141` | the pre-dig "not in sanctuary" check is not repeated (covered in the game code path) |

Deleted: 22 tests, 271.2 baseline s (21 unit tests 266.8, 1 hosted 4.4).

Second round. The saving is the deleted test's baseline seconds; assertions that moved add to the test that took them.

| deleted test | baseline s | verdict and reason | what holds its assertions | break | assertion that failed | no longer caught |
|---|---|---|---|---|---|---|
| `BossArenaGenerationTests/testNoLooseMaterialBesideTheDoor` | 9.7 | cheaper: a heavy test runs in its own process, so it generated the fixture again | moved to `testArenaMatchesTheTemplateAndOverlapsNothing` | sand placed beside the door | `BossArenaGenerationTests.swift:150` "sand beside the door" | nothing |
| `BossArenaGenerationTests/testArenaKeepsSpawnGoalVaultsAndStructures` | 9.0 | cheaper: `testArenaKeepsTheSpawnShaft` already holds the arena-free twin | moved to `testArenaKeepsTheSpawnShaft` | goal one cell to the right on a level with an arena | `BossArenaGenerationTests.swift:338` | nothing |
| `BossArenaGenerationTests/testFlagOffLeavesEveryLevelWithoutAnArena` | 5.7 | cheaper: same | moved to `testArenaKeepsTheSpawnShaft` | arena placed without the flag | `BossArenaGenerationTests.swift:334` and `:335`, all five seeds | the generator's flag-off check on levels 1 to 7 (`BossRunTests/testOtherLevelsAndPacifistRunsHaveNoBoss` still asserts no arena on level 7) |
| `NestPlacementTests/testPlacementTime` | 0.0 | low value: asserts nothing | nothing to hold | none | | one printed call time |
| `StreamedWorldSlowTests/testReplayDigestsEqualEveryTick` | 15.5 | covered by the default-tier replay | `StreamedWorldReplayTests/testTwoRunsMatchEveryTick` | each phase worker's random state salted with its index | `StreamedWorldReplayTests.swift:103` "workers 2 diverge from workers 1 at tick 16" (and 4) | a cell difference between worker counts that heals within 16 ticks with no dirty, random or report change |
| `StreamedRunTests/testRunFollowsPriorityPolicy` | 3.1 | cheaper: the same run as `testPriorityRunKeepsGrownViewResident` | moved there, none dropped | none (merge) | | nothing |
| `WandLightDarkCaveTests/testTheTipChangesSideAtTheTurn`, `testTheGlowSlidesAlongTheCeilingWithTheTip`, `testSheRunsTurnsAndStopsAtTheTicksTheRationaleNames` | 3.9 | cheaper: three plays of one scenario | merged into `testTheGlowFollowsHerTipAsSheRunsTurnsAndStops` | none (merge) | | nothing |
| `LevelCompleteTransitionTests/testDigToExitLeavesNoPaintForLevelTwo` (hosted) | 1.7 | duplicate of the arrival section of another test | `testExitShaftEndsWithItsRunGeneration` | `exitShaftGeneration = nil` deleted in `SimulationWorker.swift` | `LevelCompleteTransitionTests.swift:907` "arrival: the exit shaft job outlived the level" (also `:886`, `:909`; the deleted test failed too) | nothing known |

### Cheaper versions that check less

| test or group | no longer caught |
|---|---|
| fall death and fall-then-hazard `testTwoFreshRunnersEndEqual` | the tick of the first difference (the end digest still differs) |
| patrol and gold `testTwoFreshRunnersEndEqual` | the same |
| render test | a failure that only a 320x180 render of a further scenario shows |
| lighting benchmarks | gate logs no longer give timing lines usable as samples |
| lava lighting comparison | a difference on fewer than four frames in a row |
| lit-frame test (`testOnlyThisScenarioIsRenderedWithTheGamesAmbient`) | nothing renders past frame 20 in that test |
| lava band seed test (renamed) | the record that seeds 1 and 2 ended hurt |
| `CaptureComparisonRefModeTests` | the second output file name |
| four brush outline tests | no settled view; they no longer read the cave-run route file (the route groups still run it) |
| pointer cell test | the pointer cell is no longer compared from a settled camera |
| L3 signal cases | a difference between SIGINT and SIGHUP handling in `--full`'s lane group and in `--scripts`' |
| diagnose Tests 2 to 7 | one diagnostic run per broken fixture |

The remaining cheaper versions (UI catalog, watchdog case) lose nothing.

The cheaper determinism tests still fail under the random-seed break: `StreamedFallDeathTests.swift:104`,
`StreamedFallThenHazardTests.swift:68`, `StreamedTerritoryPatrolScenarioTests.swift:123`,
`StreamedGoldPickupTests.swift:83`, and the render test at `ScenarioCaptureTests.swift:383` and `:388`.

Second round (breaks temporary; line numbers are from the run that had the break):

| test | no longer caught | break | assertion that failed |
|---|---|---|---|
| `testLevelOneAddsOnlyHarmlessCreaturesToMain` (static roster check; the attacker cap moved into the broad roster test) | the attacker cap in a local run without `NOIRPX_SLOW_TESTS=1` | `.basher` added to level 1's roster; each species' spawn budget tripled | `CreatureRosterBreadthTests.swift:155` "added: [... basher]"; `:115` "(9) is greater than (7)" |
| `testSameSeedRunsMatchAtEveryLevel` (quarter-size worlds) | digest equality on full-size worlds, the level-8 arena included (still held by `testEverySeedHasOneArenaAndRepeats` and `BossRunTests/testFightIsTheSameForEveryWorkerCount`) | one creature turn in 20 skipped by an unseeded draw | `CreatureRosterBreadthTests.swift:169`, all eight levels |
| `testFullMatrixOneToFiveValidNests` (8 worlds, not 40) | the one-to-five count and rule check on the other four seeds at full size | minimum distance from the spawn set to 0 | `NestPlacementTests.swift:292` in `testExclusionZones`; the matrix itself passed |
| `testOffOnAndDelayedRunsMatchEveryStep` (slow tier digests the same steps as the default tier) | a difference that appears and heals between two digest steps | the background worker generates from another seed | `StreamedPregenerationTests.swift:27` "on: first step that differs from the off run" and "delayed" |
| UI catalog tests (one starting run per call) | nothing: the catalog pictures are byte-identical (63 entries) | none | |
| `testDifferentPocketMaterialsAreNeverAdjacent` (strips at rows 0 and 2,048 of each band) | the strips at rows 1,024 and 3,072 of each band | no seam between the pocket materials | `StreamedWorldSlowTests.swift:41` "ice at (8002, -505) touches slime" |
| `testDigToExitReachesTheSanctuaryWhateverTickItDigsOn` (ticks 0, 70, 200) | digs on ticks 40 and 80 | none | |
| `testDigToExitFromHeightsAboveTheBand` (heights 1, 4, 5, 40) | heights 2, 3, 8, 13 and 20 | none | |

### Determinism, replay, save and resume, thread safety

| guarantee | state |
|---|---|
| determinism and replay | each deleted or cheapened test has a surviving test shown failing under a break (tables above) |
| save and resume | untouched: no deleted or cheapened test guarded it (the three scenario deletions above also compared debris and used sanctuaries between two fresh runs) |
| thread safety | the deleted priority replay is covered by the worker-count break; the TSan gate runs the same flags and tests |

Second round:

| guarantee | state |
|---|---|
| determinism and replay | the deleted slow replay digest: `StreamedWorldReplayTests/testTwoRunsMatchEveryTick` fails under a break in the worker random state. The cheaper same-seed and pregeneration tests each fail under their own break, and the arena comparisons fail where they moved (`testArenaKeepsTheSpawnShaft`). Lines in the two tables above |
| save and resume | no deleted or cheapened test guards it |
| thread safety | the TSan gate still selects `testOffOnAndDelayedRunsMatchEveryStep` and passed with its 8 replay tests |

### Deferred verdicts

The first round deferred these; the second closes each. **Overtaken** means that the merge "boss-arena-daily-seeds:
merge agent/boss-arena-daily-seeds into main" had already removed what the verdict was about. Commits are named by their
subject. Times are summed per-test seconds of the test named, before and after, loaded and indicative only.

| # | test or change, and verdict | state | commit, or reason | s before -> after |
|---|---|---|---|---|
| 1 | `testPlacementSucceedsOnThreeHundredSeeds`: covered. Gone at the second judgement, so no second verdict | overtaken | | |
| 2 | `testArenaKeepsTheSpawnShaftOnEnclosedSeeds`: cheaper, a synthetic-grid placer test. Gone at the second judgement; `testPoolThatSealsTheSpawnInBecomesRock` is that test (keep) | overtaken | | |
| 3 | `testNoLooseMaterialBesideTheDoor`: cheaper, both judgements | done | Check the cells beside the arena door in the template test | 11.5 -> deleted |
| 4 | `testArenaKeepsSpawnGoalVaultsAndStructures`: cheaper. First answer: generate one daily world. Second, carried out: fold the equalities into `assertKeepsTheSpawnShaft`, so they run on five seeds, not one | done | Compare spawn, goal, vaults and structures beside the spawn shaft | 15.2 -> deleted |
| 5 | `testFlagOffLeavesEveryLevelWithoutAnArena`: cheaper. First answer: assert on the flag-off level-8 world of another test. Second, carried out: assert on `plain.world` in `assertKeepsTheSpawnShaft` | done | Check the flag-off level in the spawn shaft comparison | 19.7 -> deleted |
| 6 | `testCaveRunSamplePlacesEveryRosteredSpeciesButTheListedGaps`: cheaper, stored output, 72 runs to 40. Gone at the second judgement, replaced by `testCaveRunsPlaceABroadRosterAtEveryLevel` (keep) | overtaken | | |
| 7 | `testLevelOneAddsOnlyHarmlessCreaturesToMain`: cheaper | done | Check level 1's additions on the roster | 9.9 -> 0.0 |
| 8 | `testSameSeedRunsMatchAtEveryLevel`: cheaper; its daily-seed part was already done | done | Replay the eight levels in quarter-size worlds | 59.3 -> 11.7 |
| 9 | `testFullMatrixOneToFiveValidNests`: cheaper | done | Place nests in one daily world per level | 137.8 -> 27.5 |
| 10 | `testPlacementTime`: low value | done | Delete the nest placement timing without an assertion | 0.0 -> deleted |
| 11 | `testOffOnAndDelayedRunsMatchEveryStep`: cheaper | done | Take pregeneration digests at the same steps in both tiers | 98.9 -> 15.6 |
| 12 | shared `CaveRun` in `UICatalog.swift`: cheaper | done | Generate the UI catalog's starting run once per call | `testRenderingTwiceGivesIdenticalBytes` 21.3 -> 6.1; entry tests 8 to 10 -> 0.1 to 0.2 |
| 13 | three `WandLightDarkCaveTests` moments on one play: cheaper. One test holds all three, because the unit runner puts separate tests in separate processes | done | Play the wand light cave once for its three checks | 4.4 -> 0.9 |
| 14 | `testDifferentPocketMaterialsAreNeverAdjacent`: cheaper | done | Scan two strips per band for touching pocket materials | 33.5 -> 16.7 |
| 15 | `StreamedWorldSlowTests/testReplayDigestsEqualEveryTick`: covered | done | Delete the slow per-tick replay digest | 14.8 -> deleted |
| 16 | `testEntryThrowsExactlyOnceFromEveryHeight`: cheaper, supply empty chunks | not done | Chunk generation is not the cost: of 13,721 main-thread samples, `Simulation.advance` 54.6%, chunk generation 15.0%, `makeRun` 14.8% | |
| 17 | `testRunFollowsPriorityPolicy`: cheaper, merge with row 18 | done | Check streaming policy and view residency in one run per script | 3.1 -> deleted |
| 18 | `testPriorityRunKeepsGrownViewResident`: cheaper, takes row 17's assertions | done | Check streaming policy and view residency in one run per script | |
| 19 | `testDigToExitLeavesNoPaintForLevelTwo`: duplicate | done | Delete the dig-to-exit test the exit shaft test repeats | 2.4 -> 0 |
| 20 | `testDigToExitReachesTheSanctuaryWhateverTickItDigsOn`: cheaper | done | Dig to the exit on three run ticks instead of five | 55.6 -> 31.6 |
| 21 | `testDigToExitFromEveryHeightAboveTheBand`: cheaper; now `testDigToExitFromHeightsAboveTheBand` | done | Dig to the exit from four heights instead of nine | 255.4 -> 106.2 |
| 22 | pinned-seed kind assertions of `testArenaKeepsTheSpawnShaft` (part of a keep) | overtaken | | |
| 23 | seed 42 in `testTooSmallWorldHasNoArena` (part of a keep) | done | Take the too-small arena worlds from the daily seed | 11.7 -> 7.0 |
| extra | doc comment in `StreamedLavaBand.swift`: trim | done | Describe the lava band seed by what it shows | no test |

Of rows 1 to 23, 18 are done, 4 overtaken and 1 not done.

`StreamedWorldBlendTests/testTerrainVersionIsFour` (duplicate) is not among the rows. The first round did not delete it
(its totals counted it deferred, while `unit-tests.tsv` and its batch table said done); it is overtaken, removed by
"daily-world-january-3-failures: Give every streamed world a floor under its start".

The second judgement of `worldgen-1` has one non-keep verdict on a test that none of the rows covers:
`BossArenaGenerationTests/testBossArenaKeepsShaftExitOpen`, cheaper. It is not carried out here; follow-up
`test-suite-apply-judged-batches`.

The first round's deletions that lean on `StreamedRunReplayTests` and `StreamedWorldPriorityReplayTests` stand:
`boss-arena-daily-seeds` changed only an import, a seed literal and comments in the former, and a comment in the latter.

### Typed seeds in hosted tests

A test that types a seed into the app takes the day's seed (`DailyWorld.seeds`) unless what it asserts holds only for
the recorded world. The route scripts themselves are unchanged: `HeadlessStateRouteTests` puts the day's seed in for
every route that types a seed, except those in `fixedSeedRoutes`.

- On the day's seed: the routes `boss-arena`, `brush-outline`, `cave-run`, `debug-panel`, `died`, `inventory`, `map`,
  `material-picker`, `paused`, `sanctuary`, `sanctuary-perk-taken`, `sanctuary-shop-rerolled`,
  `sanctuary-wand-assembly` and `streamed-creature`; in `HeadlessHostTests`, the `startRun` helper, the slider drag test
  and `testPointerCellRecomputedAsCameraMoves`. Both classes passed on each of the five daily seeds.
- Not done, still on a fixed seed; follow-up `hosted-route-daily-seeds`. The routes below compare no stored output, so
  the stored-output exception of `AGENTS.md` does not cover them. They were not tried on the daily seeds.

| route | seed | what holds only for that world |
|---|---|---|
| `sanctuary-shop-bought` | 42 | buys offers 10, 7, 5 and 0 of that seed's 11-offer list |
| `streamed-hurt` | 2 | a first fall that hurts |
| `streamed-corridor` | 28 | a first fall that hurts and does not kill; seed 7 dies from the same start (`docs/game-states.md`) |
| `streamed-died` | 351 | a lethal first fall |
| `streamed-map`, `streamed-map-local` | 7 | two blasts at a fixed pixel, then a recorded survivable drop of about 290 cells |
| `streamed-sanctuary` | 6275742153477980177 | a recorded path walked to fixed depths |
| `streamed-run`, `streamed-gallery`, `explosion-brush` | 7 | the test asserts full health; `explosion-brush` lost health in 3 of 46 runs on random seeds |

Other typed numbers in hosted tests name no generated world (text entry, slot metadata, authored fixtures, parser
input, audio and renderer keys), with one exception that is left as it is:
`GameModelTitleScreenTests` types a seed and calls `restart()`, which discards the text and loads the app's default
world, seed 42.

### Break proofs added for existing assertions

Four assertions of the first round had no break of their own. Each break was temporary; line numbers are from the run.

| assertion | break | failing line |
|---|---|---|
| the app screen is `.playing` after `dig-to-exit` | `model.pause()` at `.arrived` in `HeadlessSession.swift` | `HeadlessStateRouteTests.swift:220`: `("paused") is not equal to ("playing") - sanctuary-perk-taken` |
| gate self-test: unit tests get the benchmark gate variable | the variable removed from `checks.sh` | `L1 --full runs its steps and no others: the unit tests did not get NOIRPX_BENCHMARK_GATE=1` |
| gate self-test: one CPU time line per step | the CPU line removed | `L1 --full runs its steps and no others: not one CPU time, in seconds, for each step` |
| gate self-test: TSan build is a step of its own | the build step removed | `L1 --full runs its steps and no others: not exactly the --full steps` |

### Judged tests by batch

#### hosted-run-1

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| LevelCompleteTransitionTests | testDigToExitFromEveryHeightAboveTheBand | 115.7 | cheaper | done: renamed testDigToExitFromHeightsAboveTheBand | the worker clear does not depend on height; keep heights 1, 4, 5, 40 (about 51 s) |
| LevelCompleteTransitionTests | testDigToExitReachesTheSanctuaryWhateverTickItDigsOn | 35.6 | cheaper | done | outcome did not depend on the dig tick; keep ticks 0, 70, 200 (about 21 s) |
| LevelCompleteTransitionTests | testExitShaftEndsWithItsRunGeneration | 8.9 | keep | kept | only test of a restart before the request, mid-fall, and a stale generation |
| LevelCompleteTransitionTests | testTriggerRearmsForLevelTwoLatch, testNewRunAfterLatchRearms, testCompletionSendsOneNextLevelThenSanctuaryThenLevelTwo, testLevelTransitionsKeepRunIdentity, testPlayTimeNeverDropsThroughSanctuaryAndLevelTwo, testTwoContinueTapsEnterLevelTwoOnce, testSaveAndQuitInSanctuaryLoadsBackAndExits, testBuySpellAndWandShowInEditAndCarryToLevelTwo, testNoSanctuaryStartsLevelTwoDirectly, testExitReadoutFallsAndHidesInSanctuary, testSaveInSanctuaryWritesSlotWithNextLevel, testDigToExitRefusesTitlePausedAndSanctuary, testPausedLatchSendsNothingUntilResume, testIndexedBuyTagBuysEachKind, testOutOfRangeBuyTagIgnored, testGoldGrantHasNoPlayerPath, testPanelKeysActOnlyWhilePanelShown, testExitShaftClearHasNoPlayerPath, testRenderFrameCarriesExitBoundaryRowOnFullAndIncrementalPaths | 24.2 | keep | kept | each pins a distinct behaviour, including the sanctuary save and resume tests |
| LevelCompleteTransitionTests | testDigToExitLeavesNoPaintForLevelTwo | 1.7 | duplicate | done | covered by the arrival section of testExitShaftEndsWithItsRunGeneration |
| HeadlessStateRouteTests | testRouteGroup5, testRouteGroup2, testRouteGroup1, testRouteGroup3, testRouteGroup6, testRouteGroup4, testRouteGroup8, testRouteGroup0, testRouteGroup7, testRouteGroup9 | 140.3 | keep | kept (assertions added after dig-to-exit) | only test that runs the 30 goto route scripts; pacing is written into the routes |
| HeadlessStateRouteTests | testStreamedRoutesTypeTheirSeed, testRunSummaryNamesTheSeedOrSaysNoRun, testRoutesLeaveUntilOnTheSharedLimit, testEveryAppScreenHasARoute, testRouteGroupsStayBounded | 0.1 | keep | kept | static guards on the route files |

#### scenarios-1

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| ScenarioCaptureTests | testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint | 128.6 | cheaper | done | 160x90 and 320x180 show the same cells; render 320x180 for one cave and one streamed scenario |
| ScenarioCaptureTests | testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits | 10.3 | keep | kept | only test of the guard that stops the ffmpeg tests hanging |
| ScenarioCaptureTests | testCaptionShowsEachFramesHealthOnlyWhenOptedIn, testCLIReportsFFmpegFailuresAndExitsOne, testRenderWithFFmpegThatExitsBeforeReadingLeavesNoPNG, testRenderWithFFmpegThatDrainsInputThenFailsLeavesNoPNG, testRenderWithMissingFFmpegOverrideFailsBeforeAnyFile, testRenderWithFFmpegThatDrainsInputThenFailsCleanly, testRenderWithFFmpegThatExitsBeforeReadingFailsCleanly, testFrameIndexPastTheEndFailsAfterRenderAndKeepsTheMP4, testFramesLeaveTheStreamBytesAndFileSetUnchanged, testFramesWriteChosenFramesBesideTheMP4, testPNGWriteFailureAbortsTheRender, testWatchdogProbeListsOnlyNewDescendants, testFrameCountMatchesTheRenderedCount, testFramesRejectedOutsideRenderMode, testFillUnloadedChunksPaintsOnlyNonResidentChunks, testFramesListErrorsHaveTheirOwnCase, testOddAndSingleTickDurationsEndOnTheFinalFrame, testRenderDrawsEveryMaterialInView, testRenderAppliesLightingOverScenarioAmbient, testFFmpegLocatorPrecedenceAndInvalidOverrides, testFramesParseToSortedExpandedIndices, testUnknownScenarioFailsWithoutCreatingAFile, testCaptionFallsBackToScaleOneWhenTooWide, testLegacyArgumentsAreNotAScenarioCommand, testListParses, testMissingScenarioIdRejected, testOutValidated, testRenderParsesWithDefaultsAndExplicitSize, testScenarioWithRefRejected, testSizeAndUnknownArgumentsRejected, testUnknownArgumentListsFrames, testWatchdogStallRuleFiresOnlyWithoutProgress | 14.6 | keep | kept | the ffmpeg-failure tests take different paths |
| StreamedFallDeathTests | testTwoFreshRunnersEndEqual | 73.5 | cheaper | done | hashing every resident cell twice per tick is the cost; stateDigest is still compared at the end |
| StreamedFallDeathTests | testCaptionShowsTheHealthBeforeAndAfterTheFall, testHeldMoveAndJumpDoNotMoveTheDeadCharacter, testFallKillsAtTheMeasuredTick | 10.5 | keep | kept | includes the only health-caption check on the streamed render path |
| StreamedFallDeathTests | testEveryCapturedFollowViewIsResident | 2.1 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |
| StreamedFallThenHazardTests | testTwoFreshRunnersEndEqual | 60.1 | cheaper | done | hashing every resident cell twice per tick is the cost; stateDigest is still compared at the end |
| StreamedFallThenHazardTests | testFallThenBiteAtTheMeasuredTicks, testTimeBoxIsTheBitePlusTheHold | 1.5 | keep | kept | measured-tick acceptance that AGENTS.md requires |
| StreamedFallThenHazardTests | testFingerprintIsRecorded | 0.0 | covered | done | the committed fingerprint test reads the file for every catalog id |
| StreamedBandBoundaryTests | testTwoFreshRunnersEndEqual | 40.0 | covered | done | covered by the committed fingerprint test (and the catalog render test): same end state, and across processes |
| StreamedBandBoundaryTests | testDescentCrossesTheSanctuaryAndShowsBothBiomesAtTheMeasuredTicks | 1.8 | keep | kept | no reason given in the report |
| StreamedBandBoundaryTests | testEveryCapturedFollowViewIsResident | 1.0 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |
| StreamedSanctuaryCrossingTests | testTwoFreshRunnersEndEqual | 41.4 | covered | done | covered by the committed fingerprint test (and the catalog render test): same end state, and across processes |
| StreamedSanctuaryCrossingTests | testCharacterRestsInTheSanctuaryAndLeavesAtTheMeasuredTicks | 0.9 | keep | kept | no reason given in the report |
| StreamedSanctuaryCrossingTests | testEveryCapturedFollowViewIsResident | 0.4 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |

#### hosted-run-2

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| HeadlessHostTests | testDigToExitBlocksUntilTheSanctuary | 4.4 | covered | done | re-judged from cheaper to covered: the five sanctuary routes run the same digToExit (verdicts/h2-rejudgement.md) |
| HeadlessHostTests | testLoadingTransitionHidesOutline, testPauseAndExitHideOutline, testPaintHoldFeedsCenter, testMoveDrivesBrushPointer | 13.7 | cheaper | done | no assertion needs the cave-run settle; start the run and step 2 frames (about 6 s for the four) |
| HeadlessHostTests | testPointerCellRecomputedAsCameraMoves | 2.4 | cheaper | done | the assertions compare samples and need no settled start; drop wait 1500 (about 1.5 s) |
| HeadlessHostTests | testStateReportsWorkerTimingPercentilesOfARun, testASliderDragFromThePauseMenuSettingsNeverPaints, testARightPressBelongsToWhereItBeganWhereverItIsReleased, testARightDragOnAPauseMenuSettingsSliderChangesNoVolumeAndNeverCasts, testARightClickOnAHudControlDuringARunNeverCastsButOnTheWorldItDoes, testHUDPressStillTracksPointer, testSlidersStayClickableByNameAtAnyVolume, testChangingSettingsWritesNothingToUserDefaults, testDraggingTheSfxAndMusicSlidersDrivesOnlyThatSlider, testTitleSnapshotIsNonBlankAndUnchangedAcrossSkippedFrames, testAudioTabRectsRoundTripThroughHitTestAwayFromHalfVolume, testClickingASliderSetsItsVolumeFromThePosition, testSynthesizedClickAndEscapeChangeModelState, testASliderDragDrivesOnlyThatSliderWhereverItGoes, testCaptureRecordsItsFrameAndNeverOverwrites, testUIRectsRoundTripThroughHitTest, testDrawableAndOffscreenRendersOfTheTitleAreByteEqual, testStateFailsWhenTheFootprintCannotBeRead, testStateReportsEmptyWorkerTimingWindowsOnTheTitle, testStateReportsPositiveCurrentAndPeakFootprint, testHeadlessAudioNeverStartsTheOutputEngine, testDigToExitWatchVerdicts | 20.5 | keep | kept | each asserts a distinct host behaviour through the real view, renderer or session |

#### scenarios-2

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| StreamedLavaBandTests | testTwoFreshRunnersEndEqual | 27.6 | covered | done | covered by the committed fingerprint test (and the catalog render test): same end state, and across processes |
| StreamedLavaBandTests | testSeedIsTheFirstWhoseWidestCameraShowsLavaUnhurt | 1.1 | cheaper | done | the loop over seeds 1 and 2 pins two unused worlds; renamed testWidestCameraShowsLavaUnhurt; the scenario's doc comment was trimmed in the second round |
| StreamedLavaBandTests | testLavaComesIntoViewAtTheMeasuredTickAndStays | 0.7 | keep | kept | no reason given in the report |
| StreamedLavaBandTests | testEveryCapturedFollowViewIsResident | 0.5 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |
| StreamedBiomeTransitionTests | testTwoFreshRunnersEndEqual | 27.7 | covered | done | covered by the committed fingerprint test (and the catalog render test): same end state, and across processes |
| StreamedBiomeTransitionTests | testCharacterCrossesTheZoneWithBothBiomesInViewAtTheMeasuredTicks | 1.9 | keep | kept | no reason given in the report |
| StreamedBiomeTransitionTests | testEveryCapturedFollowViewIsResident | 0.3 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |
| GuideCorridorDescentTests | testTwoFreshRunnersEndEqual | 20.5 | covered | done | covered by the committed fingerprint test (and the catalog render test): same end state, and across processes |
| GuideCorridorDescentTests | testStreamedCaptureCompositesDepthReadout | 8.3 | keep | kept | only pixel-exact check of the streamed capture path at the shipping video size |
| GuideCorridorDescentTests | testDescentReachesDepth600AtTheMeasuredTick, testChunksInstallAfterTickZero, testCaptionBandHeightMatchesCaptionList | 0.7 | keep | kept | no reason given in the report |
| GuideCorridorDescentTests | testEveryCapturedFollowViewIsResident | 0.5 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |
| ScenarioCaptureLightingTests | testCatalogSweepReportsFrameLightSourceKinds | 11.5 | keep | kept | an open goal plans to replace its anchor; the cost is one catalog run |
| ScenarioCaptureLightingTests | testLavaMeetsWaterLitCellsMatchTheFixturePathOnEveryFrame | 9.1 | cheaper | done | both paths are pure functions of the snapshot; check every fourth frame and the last; renamed ...OnSampledFrames |
| ScenarioCaptureLightingTests | testStreamedLavaBandLitCellsUseTheBuilderLightsWithResidency, testScenarioFramesCarryTheRunsWitch, testExplosionFlashTickTenLightsOnlyWithinTheSpellLightReach, testCreaturePaletteLineupEmberwingBrightensCellsNearIt, testFrameLightMapForwardsResidency, testRenderFrameTurnsAnImpactedProjectileIntoASpellLight | 2.6 | keep | kept | a goal's acceptance names one of them |
| StreamedLitBackgroundTests | testTwoFreshRunnersEndEqual | 15.1 | covered | done | covered by the committed fingerprint test (and the catalog render test): same end state, and across processes |
| StreamedLitBackgroundTests | testBothBiomeBackgroundsAndTheSweepingLightAppearAtTheMeasuredTicks | 1.9 | keep | kept | no reason given in the report |
| StreamedLitBackgroundTests | testEveryCapturedFollowViewIsResident | 0.7 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |
| StreamedTerritoryPatrolScenarioTests | testTwoFreshRunnersEndEqual | 15.7 | cheaper | done | hashing every resident cell twice per tick is the cost; stateDigest is still compared at the end |
| StreamedTerritoryPatrolScenarioTests | testMemberPatrolsFarFromTheCharacter | 0.8 | keep | kept | no reason given in the report |
| StreamedTerritoryPatrolScenarioTests | testEveryCapturedFollowViewIsResident | 0.5 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |
| StreamedGoldPickupTests | testTwoFreshRunnersEndEqual | 11.1 | cheaper | done | hashing every resident cell twice per tick is the cost; stateDigest is still compared at the end; only scenario check of runGold and pickups |
| StreamedGoldPickupTests | testEveryCapturedFollowViewIsResident | 0.3 | covered | done | covered by the render test, which asserts framesWithUnloadedChunks == 0 for every streamed scenario; the three sizes give one viewport |
| StreamedGoldPickupTests | testKillDropsGoldTheCharacterWalksOverAndCollects | 0.2 | keep | kept | no reason given in the report |

#### streamed-1

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| StreamedWorldSlowTests | testFullDescentMeetsCeilingsAndTickBudget | 64.7 | keep | kept | only enforcement of the streaming benchmark's dwell reasons |
| StreamedWorldSlowTests | testDifferentPocketMaterialsAreNeverAdjacent | 32.7 | cheaper | done | one full-width interior strip still exercises the seam; offsets 0 and 2048 (about 16 s) |
| StreamedWorldSlowTests | testReplayDigestsEqualEveryTick | 15.5 | covered | done | covered by StreamedWorldReplayTests/testTwoRunsMatchEveryTick (about 15 s) |
| StreamedWorldSlowTests | testPerCellReferenceMatchesRectsAcrossEveryBoundary | 1.2 | keep | kept | no reason given in the report |
| StreamedPregenerationTests | testOffOnAndDelayedRunsMatchEveryStep | 79.0 | cheaper | done | the gate's slow tier forces a digest on every step; the sparse schedule still puts every installed chunk in one (about 64 s) |
| StreamedPregenerationTests | testCacheStaysBoundedAndInsideKeep, testIdleWorkersServeNextStepFromCache, testCacheInstallsKeepCreatureSpawnPlansUntilEviction, testStalledWorkersNeverBlockSteps, testLateWorkerResultIsDiscardedAndTickGenerates, testPregenerationIsOnByDefault, testReleasingWorldStopsWorkers, testCacheByteCostMatchesDocumentedBound | 6.2 | keep | kept | only class testing ChunkPregenerator; also the TSan lane's thread-safety proof |
| StreamedRunBodySplashTests | testEntryThrowsExactlyOnceFromEveryHeight | 42.5 | cheaper | not done: generation is not the cost | supply empty chunks for the restored window instead of generating terrain (up to about 35 s, unmeasured) |
| StreamedRunBodySplashTests | testReplayMatchesAfterSaveBetweenQueueAndApply | 23.8 | keep | kept | only streamed save between queueing and applying a throw; save/resume and worker-count proof |
| StreamedRunBodySplashTests | testFailedStepQueuesNoThrow, testJumpShortDropAndLongFallSplashWaterAndOil, testFatalLandingAndDeadCharacterThrowNothing, testHardSandLandingThrowsBesideFeet | 7.3 | keep | kept | no reason given in the report |
| StreamedWorldPrioritySlowTests | testPriorityReplayDigestsEqualEveryTick | 51.3 | covered | done | covered by StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick |
| StreamedWorldPrioritySlowTests | testFullPriorityDescentPasses | 7.4 | keep | kept | only full 4,096-tick benchmark of the shipped residency policy |
| StreamedWorldBlendTests | testZonePocketsOfDifferentOwnersAreNeverAdjacent | 13.9 | keep | kept | only owner-seam proof for the blend zones |
| StreamedWorldBlendTests | testDeeperOwnerShareRisesAcrossEveryZone | 11.5 | keep | kept | only share-gradient proof for the blend zones |
| StreamedWorldBlendTests | testDeeperPaletteShareRisesOnEqualThresholdBoundaries | 8.8 | keep | kept | named in an open goal; its 32-seed pool is removed by the other session's pending diff |
| StreamedWorldBlendTests | testBlendZonesStayWithinActingBudget, testRectPathMatchesReferenceInBlendZones, testCellsOutsideBlendZonesMatchPinnedFingerprint, testOwnerNoiseStepBetweenNeighboursIsAtMost2304, testBoundaryMovesAtMostOneRowPerColumn, testBlendWeightRisesFromZeroToFullAcrossTheZone | 2.7 | keep | kept | includes stored output on two recorded seeds, which the seed rule allows |
| StreamedWorldBlendTests | testTerrainVersionIsFour | 0.0 | duplicate | overtaken | StreamedWorldGeneratorFingerprintTests asserts the same constant |

#### presentation-4

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| UICatalogTests | testRenderingTwiceGivesIdenticalBytes | 14.5 | keep | kept | only determinism test for the catalog pictures and only duplicate-name check |
| UICatalogTests | testShopSmallPhoneEntriesDrawALitReroll | 6.6 | cheaper | done: catalog built once in the loop, and one CaveRun shared inside `UICatalog.swift` | built the whole catalog once per name |
| UICatalogTests | testBoughtSanctuaryEntryLacksTheFirstOfferOfEachKind, testHostErrorEntriesShowTheErrorWithTheDebugPanelClosed, testEveryStandardHUDComponentDrawsInSomeEntry, testStreamedGoldEntriesShowTheTotal, testShopPhoneEntryDrawsEveryOfferInsideTheSafeArea, testPerkEffectsEntriesShowTheEffectiveManaCost, testQuickHandsWandPanelEntriesShowTheEffectiveRecharge, testWandAssemblyEntryDrawsAPanelReadyToAssemble, testRerollUsedEntryKeepsKindCountsAndDimsReroll, testSanctuaryPerkEntriesShowTheChoice, testDeathSummaryEntriesListPerksAndWand, testLevitationMasterEntryShowsAHalfFullBarOfTheEffectiveMaximum, testCatalogPlayerStatusesSceneCarriesStatuses, testStreamedEntriesShowDepthAndMap | 55.1 | keep | kept | each pins that a named entry shows what its name promises |
| LightingBenchmarkTests | testLightingPassTimings, testEmitterMergeTimings | 33.4 | cheaper | done | asserts no timing; gate samples are read by nobody; fewer samples keep every assertion |
| LightingBenchmarkTests | testEmitterMergePictures | 0.0 | keep | kept | skips in the gate; the documented hand tool |

#### scenarios-3

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| ScenarioFingerprintTests | testCommittedFingerprintsMatchEveryCatalogScenario, testRecorderWritesStaleRemovesAndSparesOtherFiles, testFingerprintFollowsStateTheMaterialDigestLeavesOut, testNoFingerprintOutlivesItsScenario, testRecordCommandParsesExactlyOneDirectory | 11.5 | keep | kept | only test comparing all catalog end states with committed values, across processes; AGENTS.md requires it |
| SandboxRunnerTests | testEveryCatalogScenarioReplaysIdentically | 11.3 | covered | done | covered by the fingerprint test and the catalog render test; its compared fields are fingerprint inputs |
| SandboxRunnerTests | testCastWandFiresTheLoadoutInSlotOrderWithPayload, testMoveIsHeldUntilTheNextMove, testPaintCannotOpenTheBorderRing, testCastSpawnsProjectileAndZeroDistanceCastFails, testDurationOneRunsOneTick, testCastWandThatCannotStartThrows, testInitLoadsSpellsAndCreaturesInDeclarationOrder, testInitSelectsLayoutPerksAndGivesTheWandTheirValues, testInitStampsShapesInOrderInsideAWallRing, testPaintAppliesOnTheNextMaterialTick, testStepRunsExactlyTheTimeBoxThenRefuses | 0.2 | keep | kept | runner contract; 0.2 s or less each |
| StreamedSandboxRunnerTests | testTwoFreshRunnersMatchFingerprintAndDigest | 5.5 | keep | kept | the runner-level per-tick streamed replay test |
| StreamedSandboxRunnerTests | testOtherStreamedShowcasesEndAliveAtFullHealth | 5.0 | keep | kept | not covered: an intended fingerprint re-record would hide a showcase that ends hurt |
| StreamedSandboxRunnerTests | testStepPastTimeBoxThrowsAlreadyFinished, testCaveInitKeepsFieldsInCave, testStreamedCastSpawnsAPlayerProjectile, testStreamedCastValidatesAimAndSpell, testStreamedRejectsPaintAndCastWand, testCaveRunnerRejectsStreamedScenario, testStreamedRejectsCameraOutsideRange, testStreamedRejectsInvalidStart, testStreamedRejectsMoveOutsideRangeAndInputOutsideTimeBox, testStreamedRunnerRejectsCaveScenario | 0.3 | keep | kept | validation and rejection contract; 0.22 s or less each |
| StreamedTerritoryAggroScenarioTests | testTwoFreshRunnersEndEqual | 9.6 | covered | done | covered by the fingerprint test, StreamedRunReplayTests band replay and StreamedSandboxRunnerTests |
| StreamedTerritoryAggroScenarioTests | testEveryCapturedFollowViewIsResident, testMemberChasesTheCharacterFromBeyondDetection | 0.4 | keep | kept | measured-tick acceptance that AGENTS.md requires and the follow-view check, which also checks the default video size |
| StreamedCreatureEncounterTests | testTwoFreshRunnersEndEqual | 8.4 | covered | done | covered by the fingerprint test, StreamedRunReplayTests band replay and StreamedSandboxRunnerTests |
| StreamedCreatureEncounterTests | testCharacterMeetsBitesAndKillsTheScuttler, testEveryCapturedFollowViewIsResident | 0.6 | keep | kept | measured-tick acceptance that AGENTS.md requires and the follow-view check, which also checks the default video size |
| StreamedRangedCreatureShotTests | testTwoFreshRunnersEndEqual | 7.6 | covered | done | covered by the fingerprint test, StreamedRunReplayTests band replay and StreamedSandboxRunnerTests |
| StreamedRangedCreatureShotTests | testEveryCapturedFollowViewIsResident, testCharacterAndShooterAreInViewFromTheFirstShotToTheHit, testGeneratedRangedCreatureShotHitsTheCharacterWithinTheTimeBox | 0.6 | keep | kept | measured-tick acceptance that AGENTS.md requires and the follow-view check; an open goal relies on the class |
| WitchCaptureTests | testStreamedFramesDrawHerInTheRunsPose, testCaveFramesDrawHerInTheRunsPoseWithHazardMarksOnTop, testCaveReferenceFramesDrawHerInTheRunsPoseOverTheUpscaledCells, testBeaconReferenceFramesDrawHerIdleOverTheUpscaledCells, testExitDashesAreInFrontOfHer | 7.6 | keep | kept | one test per entry point; none repeats another |
| CaptureComparisonRefModeTests | testUnknownOptionOrMissingValueExitsOneWithUsage, testRefDoesNotCheckOutAndKeepsTheStream | 4.9 | keep | kept | --ref is live and each launch takes a different branch |
| CaptureComparisonRefModeTests | testOutIsRejectedWithUsageAndWritesNothing | 2.0 | cheaper | done | the file name cannot change the path; one launch in place of two |

#### streamed-2

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| StreamedCreaturesTests | testSettledSkipMatchesFullPassOverScriptedRunTicks | 13.8 | keep | kept | only proof of the settled skip on the whole run path |
| StreamedCreaturesTests | testSettledSkipMatchesFullPassOverScriptedSteps | 9.1 | keep | kept | same optimisation on bare population steps, a different path |
| StreamedCreaturesTests | testCreaturesStayInSimulatedChunksWhileStreaming, testKilledBroodmawSplitsAndTheRunRoundTrips, testContactDeathDropsQueuedWrites, testCreaturesStayFrozenAfterCharacterDies, testSplitSpawnsFewerChildrenAtTheCreatureCap, testCreatureDamagedRunRoundTrips, testKilledRecordForgetsOldestKill, testRestoreDropsCreaturesAndRepopulatesFromPlan, testCreatureBlastHurtsAndBlocksSaveWhileQueued, testCastSpellKillsCreature, testKilledSpawnDoesNotReturn, testCreatureLeavingSimulatedChunksReturnsFromPlan, testCrawlerBitesCharacter, testMaterialDeathDropsQueuedWrites, testPaintedBlastDoesNotDamageStreamedCharacter, testWanderedCreatureKeepsIdentityAndIsNotRespawned, testDisabledPopulationSpawnsNothing, testPopulationMatchesPlanOfSimulatedChunks | 4.1 | keep | kept | all under 0.9 s |
| StreamedRunTests | testRunFollowsPriorityPolicy | 3.1 | cheaper | done | identical run to the next test; merge, no assertion dropped (about 2.7 s for the pair) |
| StreamedRunTests | testStoreRoundTripThroughSession, testGalleryWalk, testFocusStepNeverExceedsDeclaredSpeed, testDescentCrossesThreeGenerationChunks, testCastChangesOnlyResidentChunks, testGalleryStartNamesItsBand, testBottomEdgeStartKeepsOnlyInWorldChunks, testAdvanceRejectsStaleResidencyAndKeepsRun, testPaintNonResidentDropsAndChangesNothing, testBiomeNameFollowsTheCharacterAcrossBoundaryOne, testResidencyMaskSemantics, testFocusClampsAtWorldEdges, testSpawnOnPadInsideSpawnRoomAndResident, testInvalidStartsThrow, testPaintResidentAppearsNextSnapshot, testFastestCharacterMovesStayWithinFocusSpeed | 13.5 | keep | kept | each under 3 s |
| StreamedRunTests | testPriorityRunKeepsGrownViewResident | 2.7 | cheaper | done | identical run to the previous test; merge, no assertion dropped (about 2.7 s for the pair) |
| StreamedRunTests | testFocusPolicyGrownViewHoleCount | 1.7 | keep | kept | pins the focus-radius policy the gated benchmark and PLAN.md rest on |

#### streamed-3

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| StreamedRunVitalsTests | testDeadRunResumes | 6.9 | keep | kept | only test that a restored dead run keeps ticking like the saved one |
| StreamedRunVitalsTests | testDamagedLivingRunRoundTrips | 6.7 | keep | kept | only resume test with health below full |
| StreamedRunVitalsTests | testDeadRunWritesNothing, testNonResidentLavaIsNoHazard, testThrowingStepChangesNoVitalsOrOwnerBody, testDeadRunRoundTrips, testDeadCharacterIgnoresInputsAndKeepsVitals, testFallParityWithCaveRun, testOwnerBodyCellsFollowCharacter, testSafeFallCostsNoHealth, testLethalFirstTickLavaParity, testLavaPocketDamagesEveryTickThenStopsAfterRemoval, testFirePocketDamagesAtTheFlatRateAndSetsFireCause, testAcidPocketDamagesPerCellAndSetsAcidCause | 4.8 | keep | kept | no reason given in the report |
| StreamedWitchHatTests | testAHatSheNeverMeetsReturnsAfterEighteenHundredTicks | 4.9 | keep | kept | 1,800 is the production constant |
| StreamedWitchHatTests | testAHatThatIsOffChangesNoDigestAndNoSave | 3.9 | keep | kept | replay and save compatibility proof |
| StreamedWitchHatTests | testEqualRunsGiveEqualHatsOnEveryTick, testTheHatRestsOnTheSideAwayFromTheBlast, testALethalBlastLeavesTheHatOffUntilTheCollapseIsOverWhileTheWorldGoesOn, testABlastThatReachesHerFreesTheHatAndOneJustShortDoesNot, testMeetingTheHatReturnsItFromTheThirtiethTickOnAndTheNextBlastFreesItAgain, testRestartAndRestoreWearTheHat, testFlyingToANonResidentChunkReturnsTheHat, testAHatOutsideTheSimulatedChunksReturns, testEnteringASanctuaryReturnsTheHat, testHerOwnBlastFreesTheHat | 5.5 | keep | kept | includes the hat's determinism test |
| StreamedWitchCollapseTests | testTheCollapseChangesNoStreamedDigestOrSave | 8.1 | keep | kept | only proof that a collapsing body changes neither digest nor save |
| StreamedWitchCollapseTests | testTwoRunsCollapseIdentically, testNoJointEntersAChunkThatIsNotResident, testACollapseStepAllocatesNothing, testABlastEventChangesNothing, testAdvanceCollapseLeavesTheStreamedWorldAlone, testStreamedDeathReleasesOnce | 5.3 | keep | kept | no reason given in the report |

#### scenarios-4

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| SandboxShowcaseTests | testLavaMeetsWaterBoilsFarMoreWaterThanItTurnsToStone, testLevelExitBandShowcaseDrawsMarkerThroughScenarioRender, testPlayerHazardStatusesOutlastContact, testMaterialTerrainTiersInteractionsWithinTimeBox, testBombCraterDigsSandAndRockWithinTimeBox, testBrakedFallClimbsAtFullSpeedThenBrakesTheDropAndLandsUnharmed, testLiquidImpactSplashPlaysEachLanding, testWaterGlintLightsSurfaceAtGrazingAngles, testLavaPoursThroughTheBurningFireColumn, testFireboltsIgniteTheOilPool, testPlayerStatusEffectsShowsBurningThenWetThenStun, testPayloadSpeedUpThrowsTheSecondBombFarther, testLightThroughLiquidsTintsSubmergedSand, testCreatureUnderpassChaseReachesPlayer, testCreaturePaletteLineupKeepsAllSixSpeciesAliveBesideLava, testCorpseSettlesBurnsToAshAndLootIsCollected, testGlassCannonShardKillsTheCrawlerWhoseBiteDoesNoHarm, testBombCraterDebrisLandsInWater, testWandPartFlagsInteractionFinishesInsideTheTimeBox, testCreaturesChaseHaltAtTheTrenchesAndBurn, testLiquidCurrentCarryMovesTheAirbornePlayerDownstream, testExplosionBlastShapeCratersRoundAndShadowsBehindWallWithinTimeBox, testNestedPayloadChainReleasesBothHopsInsideTimeBox, testWandPartFlagsCastsBothGroupsFreeStraightAndChained, testWandPartFlagsWithoutNoSpreadScattersTheSpells, testHazardDamageTicksLowersHealthEveryTick, testDrawManyVolleyFiresTwoSpellsTogetherAndThirdOneStepLater, testWandPartFlagsWithoutChainCastFiresOneSpellPerStep, testWandPartDropsAndIsCollectedInsideTimeBox, testHexmageVolleyHitsThePlayer, testEmissiveSelfLightKeepsLoneEmittersReadable, testWandPartFlagsWithoutAlwaysCastFiresNoFirebolts, testTimerBoltReleasesItsBombSixtyTicksIntoFlight, testLevelTransitionShowcaseErasesFallsAndLatchesInTheBand, testTurretmothBoltLowersPlayerHealthOnce, testExplosionFlashBurstFadesWithinTimeBox, testJumpBufferLandingJumpsOnFirstGroundedTick, testWandPartFlagsWithoutManaFreeCannotStartTheCast, testCreatureSpeciesGalleryKeepsEverySpeciesAliveInItsOwnChamberAndInFrame | 6.1 | keep | kept | the time-box tests AGENTS.md requires per showcase scenario; slowest 1.1 s |
| WandLightDarkCaveTests | testOnlyThisScenarioIsRenderedWithTheGamesAmbient | 2.1 | cheaper | done | only frame 20 is compared; stop each render after it |
| WandLightDarkCaveTests | testTheTipChangesSideAtTheTurn, testTheGlowSlidesAlongTheCeilingWithTheTip, testSheRunsTurnsAndStopsAtTheTicksTheRationaleNames | 3.9 | cheaper | done: merged into testTheGlowFollowsHerTipAsSheRunsTurnsAndStops | three tests replay the same scenario; build it once |

#### worldgen-1

The first answers. A second judgement of the three classes, as they were before the verdicts were carried out, is in
`verdicts/worldgen-1.md`.

| class | tests | s | verdict | status | Fable's reason |
|---|---|---|---|---|---|
| BossArenaGenerationTests | testPlacementSucceedsOnThreeHundredSeeds | 291.3 | covered | overtaken | covered by testEverySeedHasOneArenaAndRepeats |
| BossArenaGenerationTests | testArenaKeepsTheSpawnShaftOnEnclosedSeeds | 77.2 | cheaper | overtaken | drop 45 pinned seeds for a synthetic-grid placer test |
| BossArenaGenerationTests | testDoorIsReachableFromTheBottomRow, testClosedDoorSealsTheArena, testEverySeedHasOneArenaAndRepeats, testOpenRouteFromSpawnToDoorAndGoal, testArenaMatchesTheTemplateAndOverlapsNothing, testBossAndAddBodiesStandInOpenCells, testFullChargeClimbsAtLeastTheSearchBudget, testTemplateGeometryInBothOrientations, testConnectorKeepOutGeometry, testContainsBodyNeedsTheWholeBodyInside, testNoFreePositionLeavesTheGridUnchanged | 91.0 | keep | kept | five daily seeds, or 0.001 s tests |
| BossArenaGenerationTests | testArenaKeepsTheSpawnShaft | 17.8 | keep | kept (the pinned-seed kind assertions it was to drop: overtaken) | five daily seeds |
| BossArenaGenerationTests | testNoLooseMaterialBesideTheDoor | 9.7 | cheaper | done | move the 12-cell loop into the template test |
| BossArenaGenerationTests | testArenaKeepsSpawnGoalVaultsAndStructures | 9.0 | cheaper | done | generate one daily-seed world |
| BossArenaGenerationTests | testFlagOffLeavesEveryLevelWithoutAnArena | 5.7 | cheaper | done | drop the 8-level loop |
| BossArenaGenerationTests | testTooSmallWorldHasNoArena | 3.7 | keep | kept (seed 42 to daily seed: done) | no other reason given |
| CreatureRosterBreadthTests | testCaveRunSamplePlacesEveryRosteredSpeciesButTheListedGaps | 141.6 | cheaper | overtaken | treat as stored output: five recorded seeds, 72 runs to 40 |
| CreatureRosterBreadthTests | testSameSeedRunsMatchAtEveryLevel | 45.3 | cheaper | done | daily seed at 512x256, with a non-empty assertion |
| CreatureRosterBreadthTests | testLevelOneAddsOnlyHarmlessCreaturesToMain | 16.9 | cheaper | done | check the species statically; move the attacker cap into the sweep |
| CreatureRosterBreadthTests | testEverySpeciesIsDistinct, testEffectiveBudgetsStayWithinTheGlobalCap, testNoTwoBiomesHoldTheSameSpecies, testRostersAndSplitsReachNineteenSpecies | 0.0 | keep | kept | no reason given in the report |
| NestPlacementTests | testFullMatrixOneToFiveValidNests | 166.9 | cheaper | done | one full-size world per level |
| NestPlacementTests | testPlacementValidity | 1.8 | keep | kept | five daily seeds |
| NestPlacementTests | testBiomeVariation, testExclusionZones, testMaxNestsPerLevel, testBiomeNameChangesNests, testSmallWorldAndEmptyRoster, testConfigTable | 0.3 | keep | kept | no reason given in the report |
| NestPlacementTests | testPlacementTime | 0.0 | low value | done | asserts nothing |
| NestPlacementTests | testDeterminism | 0.0 | keep | kept | stored output |

### Script self-tests

Batch `gate-scripts` (`verdicts/gate-scripts.md`, per case there).

| self-test | verdict | status |
|---|---|---|
| `test-checks-build-gate.sh`: L3 SIGINT alone, SIGHUP alone, SIGTERM to the group | cheaper | done for SIGINT and SIGHUP; SIGTERM to the group stays on `--full` |
| `test-checks-build-gate.sh`: all other cases | keep ("Each covers a different mode, refusal or stop path") | kept; header corrected |
| `test-hosted-test-watchdog.sh`: post-mortem-silent | cheaper | done |
| `test-hosted-test-watchdog.sh`: all other cases | keep | kept |
| `test-diagnose-goal-queue.sh`: Tests 2 to 7 | cheaper | done |
| `test-diagnose-goal-queue.sh`: Tests 1, 8, 9 | keep | kept |
| `test-run-unit-tests.sh` | keep | kept |
| `test-footprint-run.sh` | keep | kept |
| `test-memory-headroom-gate.sh` | keep | kept |
| `test-showcase-videos.sh` | keep | kept |
| `test-measure-audio-sink-cost.sh` | keep | kept |
| `test-warning-gate.sh`, `test-bundle-sfx-assets.sh`, `test-check-test-inventory.sh`, `test-check-bundle-audio-origin.sh`, `test-bundle-music-assets.sh`, `test-legacy-input-check.sh` | keep (judged from the packet and step times only) | kept |

No script verdict touches determinism, replay, save or thread safety.

### Recorded and not carried out

Four batches the first round left are judged, with every test named in `verdicts/`. Nothing from them is carried out:
`test-suite-apply-judged-batches` takes the verdicts other than keep. No `duplicate` or `covered` row is proved by a
deliberate break yet. The test counts are those of the tree when judged.

| batch | tests | keep | cheaper | duplicate | covered | low value |
|---|---|---|---|---|---|---|
| worldgen-2 | 45 | 31 | 5 | 5 | 4 | 0 |
| worldgen-3 | 35 | 28 | 2 | 3 | 1 | 1 |
| saves-1 | 19 | 15 | 4 | 0 | 0 | 0 |
| presentation-1 | 31 | 22 | 2 | 1 | 3 | 3 |
| total | 130 | 96 | 13 | 9 | 8 | 4 |

## Classes not judged

A batch is judged when a report in `verdicts/` names its tests. The batches below are not: "held" means their files
were being changed by other work during the first round, "cut" that the round ended before reaching them. Judging costs
about USD 2.5 a batch, so each has a goal that takes it.

| batch | classes | why not judged in the first round | taken by |
|---|---|---|---|
| saves-2 | SaveResumeTests, CreatureRelationsSaveTests | held | `test-suite-judge-slow-batches` |
| saves-3 | DebrisSaveTests | held | `test-suite-judge-slow-batches` |
| saves-5 | StreamedRunDecodeMutationTests, SaveChecksumTests | cut | `test-suite-judge-slow-batches` |
| replay-1 | StreamedRunReplayTests, CaveSpawnReplayTests, PhasedScheduleTests | held | `test-suite-judge-slow-batches` |
| presentation-2 | BossRunTests | held | `test-suite-judge-slow-batches` |
| presentation-3 | CaveRunLevelTransitionTests | held | `test-suite-judge-slow-batches` |
| presentation-5 | SanctuaryShopRerollTests, SimBenchmarkAllocationRunTests, CaveRunBodySplashTests | held | `test-suite-judge-slow-batches` |
| presentation-7 | RenderFrameContractTests, HUDOverLavaEvidenceTests, WitchCollapseTests, ParityTest, PaintStrokeCoalescingTests | cut | `test-suite-judge-slow-batches` |
| presentation-8 | BossBarTests, CreatureRenderingTests, RenderGraphTests, PaintStrokeTests | held | `test-suite-judge-slow-batches` |
| hosted-run-4 | RunSavePermadeathHostTests, SanctuaryPerkHostTests, LevelBuildFailureTests, WandAssemblyHostTests | held | `test-suite-judge-slow-batches` |
| hosted-run-5 | RestartKeepsRunModifiersTests, DailyRunTests, CraftingDeliveryTests, StreamedRunSaveSlotHostTests | cut | `test-suite-judge-slow-batches` |
| hosted-io-1 | SimulationWorkerInputTests, GameModelInputAdapterTests, WitchMetalTests | held | `test-suite-judge-slow-batches` |
| hosted-io-2 | HostPhasedScheduleTests, AudioOcclusionLiveWiringTests, GameModelStingerTests | held | `test-suite-judge-slow-batches` |
| worldgen-4 | CreatureSpawnTests | cut | `test-suite-judge-remaining-batches` |
| streamed-4 | StreamedWorldPriorityTests, StreamedCreatureSpawnPlanTests | held | `test-suite-judge-remaining-batches` |
| streamed-5 | StreamedWorldGenerationTests, StreamedRunGoldTests, StreamedWorldResidencyTests | held | `test-suite-judge-remaining-batches` |
| saves-4 | SaveCodecTests | held | `test-suite-judge-remaining-batches` |
| saves-6 | SaveDecodeHardeningTests | held | `test-suite-judge-remaining-batches` |
| saves-7 | SanctuarySaveCodecTests | held | `test-suite-judge-remaining-batches` |
| saves-8 | StreamedRunCodecTests | held | `test-suite-judge-remaining-batches` |
| saves-9 | PickupSaveTests, MaterialThrowSaveTests, StreamedRunWandSaveTests | held | `test-suite-judge-remaining-batches` |
| replay-2 | WorkerInputDeterminismTests, StreamedWorldPriorityReplayTests, ReplayPlayerTests, AudioContactPhasedTests, StreamedWorldReplayTests | cut | `test-suite-judge-remaining-batches` |
| presentation-6 | CaveRunTests | held | `test-suite-judge-remaining-batches` |
| presentation-9 | WitchHatRunTests, CreatureFactionCombatTests, SnapshotTableRetentionTests | cut | `test-suite-judge-remaining-batches` |
| presentation-10 | PaintedBlastTests, SanctuaryPerkChoiceTests, SanctuaryTests | held | `test-suite-judge-remaining-batches` |
| presentation-11 | CaveRunJumpBufferTests, WitchMotionTests, LightTileListsTests, StreamedSaveHeavyDigBenchmark | cut | `test-suite-judge-remaining-batches` |
| hosted-run-3 | RunLoadTransitionTests | held | `test-suite-judge-remaining-batches` |
| hosted-run-6 | StreamedRunHostTests | held | `test-suite-judge-remaining-batches` |
| hosted-io-3 | ReplayRecorderHostTests, MetalRendererTests | held | `test-suite-judge-remaining-batches` |
| hosted-io-4 | GameModelTitleScreenTests, AudioEngineTests | cut | `test-suite-judge-remaining-batches` |
| hosted-io-5 | PaintStrokeWorkerTests, AudioEngineMusicLayersTests, GameModelMusicTests, AudioEngineMixerTests | cut | `test-suite-judge-remaining-batches` |
| hosted-io-6 | SandboxWorkerTests, WorkerWandOwnershipTests | held | `test-suite-judge-remaining-batches` |

`HeadlessWatchdogTests` (4 tests, shown as context in `presentation-4`) has no verdict because it was held;
`test-suite-judge-remaining-batches` takes it, and also the classes under 5 s.

`BossArenaGenerationTests/testAWitchStandingUnderTheBossDoesNotOverlapIt` (1 test) is not judged either: neither
judgement of `worldgen-1` names it, because it did not exist when Fable judged. It arrived from `main` with cb44484ba
("Grow the witch to 7 x 16 cells") when the branch was rebased, so the "Test counts" lists, taken before the rebase, do
not hold it. `test-suite-judge-remaining-batches` takes it.

Classes under 5 s were not packeted in the first round, which cut at 5 s: 416 classes, 4,471 tests, 251.7 s
(baseline). Of these, the 4 to 5 s ones are
`LightingMetalTests` 4.9, `WitchBodyRunTests` 4.8, `TickPassHookTests` 4.8, `GameModelDisplayStateTests` 4.7,
`RenderBossTests` 4.6, `FireLoopTests` 4.6, `StreamedWorldHeavyDigTests` 4.5, `SimulationCopyIndependenceTests` 4.4,
`SanctuaryRerollHostTests` 4.4, `LightingFrameRingTests` 4.3 and `WorkerTimingTelemetryTests` 4.0 s.

## Not verified

- No timing on a quiet machine; no time saving is measured in wall time.
- No iOS test run beyond the iOS Simulator build of `--full`.
- Second round: `scripts/checks.sh --quick` and a macOS Release launch passed. The whole hosted suite, `--full` and a
  build of each commit on its own were not run before delivery. The TSan gate was not repeated after the rebase; the
  full check of `main` runs it.
- Second round: the changed `testFullMatrixOneToFiveValidNests` passes the spawn-distance break, and the old 40 worlds
  were not run against it, so whether the old matrix caught it is unknown.
- No break shows that a wrong typed seed fails a route or host test; the evidence is the seed line each run logs.
- Peak memory of the TSan gate inside a lane.
- The cause of the three processes left after SIGTERM to the process group (see "Lanes").
- No log of a `--rerun` or `--scripts` run on the final commit.

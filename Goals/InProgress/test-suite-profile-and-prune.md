---
id: test-suite-profile-and-prune
title: Profile every test and merge check, prune the suite, and make the merge gate fast
status: inprogress
priority: 1
track: tooling
depends: []
blocked-by: [swiftpm-run-file-cache]
areas: [tests-infra, tooling]
runner: claude
complexity: 9
---

## Why

The project owner finds progress very slow because the merge checks take far too long. The owner asked for two things:
profile the tests entirely and find a way to make them faster, and evaluate how useful the tests are, deciding which
to drop, which are outdated, which are duplicates and which are covered by other tests anyway.

The figures below were read from logs of earlier runs; nothing was run for this goal. Machine load during those runs
is unknown, so use them to rank, not as a clean baseline.

`checks.sh --full`, seconds per step (steps run one after another):

| Step | Dec 28, `main-check` | Dec 26, `ragdoll-witch-cutover` | Dec 22-23, `callsite-migrate-to-core-input` (3 runs) |
|---|---|---|---|
| Hosted tests (`AppleHostTests`) | 1443 | 1272 | 1223-1277 |
| Unit tests, default and slow tier | 1199 | 991 | 395-554 |
| Phased replay gate, ThreadSanitizer | 600 | 713 | 781-897 |
| Build package-release | 547 | 89 | 175-223 |
| Hosted Release build | 203 | 181 | 169-196 |
| `hosted-test-watchdog` self-test | 218 | 219 | 132-140 |
| `run-unit-tests` self-test | 209 | 226 | 230-291 |
| Whole run | **4987** | **3999** | **3520-3768** |

Time spent queued for a heavy slot is not in these totals. A merge that restarts pays again.

Unit tests in the Dec 28 run (5187 XCTest cases, 8 jobs):
- The per-test wall times add up to about 8710 s, and 8 jobs for 1196 s is about 9570 s. The workers were therefore
  about 91% busy: better scheduling alone cannot save much of that run, the work itself has to shrink.
- The cost is concentrated: 10 tests are 45% of it, 50 tests 68%, 200 tests 88%. About 4700 tests take under 1 s each.
- `BossArenaGenerationTests` is 1602 s over 18 tests. `testPlacementSucceedsOnThreeHundredSeeds` alone is 1045 s: it
  generates 300 worlds one after another in one test.
- Next: `NestPlacementTests/testFullMatrixOneToFiveValidNests` 570 s,
  `GeneratedRangedCreatureTests/testGeneratedCaveRunsPlaceRangedKindsFromLevelThree` 463 s,
  `CreatureRosterBreadthTests/testCaveRunSamplePlacesEveryRosteredSpeciesButTheListedGaps` 459 s,
  `BossArenaGenerationTests/testArenaKeepsTheSpawnShaftOnEnclosedSeeds` 333 s.

Hosted tests in the same run (1137 tests, 1422 s, one at a time): the 25 slowest are 42%.
`LevelCompleteTransitionTests` is 360 s, of which `testDigToExitFromEveryHeightAboveTheBand` is 198 s;
`HeadlessStateRouteTests` is 157 s.

Sources: `state/autoloop/main-check/run-1.log` of the noirpx-loop-v2 skill, and `.build/checks-logs/` and
`.build/noirpx-test-timings.tsv` in the `main-check` worktree. Copy what you need early; these files get overwritten.

### Related goals

- `starting-run-cache` (in progress when this was written) caches worlds in the hosted tests and speeds up cave
  generation. Measure on a `main` that has it if it has landed; do not redo it.
- `swiftpm-run-file-cache` (Todo) covers runner estimates, shared fixtures and grouping by world. Do not build those
  here. Update its text with what this goal finds, and drop it through `goalq.py` if the findings make it pointless.
- `remove-deprecated-save-and-course-api` already removes or ports the tests of the deprecated save API.

## Scope

### 1. Profile everything

Measure on a quiet machine: no other builds, checks or loop passes. **Do not start measuring while the machine is
loaded**; wait, or do part 2 first, which is mostly reading. State the load beside every figure.

- Every step of `checks.sh --full` and `--rerun`: wall time, CPU time, and how many cores it kept busy. Include builds,
  script self-tests, the ThreadSanitizer replay and waits for a heavy slot.
- Every unit test and every hosted test: wall time, and CPU time where it can be had. The ranked tables go into the
  delivery.
- For the tests and steps that make up 80% of the time, find what they spend it on (world generation, ticking,
  rendering, fixed sleeps and timeouts, process start, compiling) with a sampling profiler, not by guessing.
- From the loop's logs: how long merges take from first check to landing, and the shares of checks, restarts and
  queueing.

### 2. Evaluate the usefulness of the tests

Go through every test class in `Tests/` and `AppleHostTests/` and every script self-test. Look at each test
individually in every class that costs 5 s or more.

**A Fable subagent decides, not the project owner.** The pass gathers the evidence (what the test asserts, its cost,
its history, candidate covering tests) and starts subagents with `model: fable`, one per batch of related classes, to
read the tests and the code they exercise and give the verdicts. The owner asked for Fable by name here, for the
verdicts only; other work follows the usual model tiers. The evidence goes in without the pass's own opinion. If the
pass finds a verdict factually wrong, it sends the facts back to Fable for a new one. If Fable is unavailable, wait or
hand the pass over; do not decide with another model and do not ask the owner.

Each entry gets one verdict:

- **keep**
- **cheaper**: same guarantee for less work (fewer seeds or ticks, smaller world, shared fixture, split so it runs in
  parallel, a unit test in place of a hosted one)
- **duplicate**: another named test asserts the same thing
- **covered**: a broader named test fails whenever this one would
- **outdated**: tests behaviour, API or a decision that no longer exists
- **low value**: cannot realistically fail, restates the implementation, or is a one-off measurement or evidence
  picture that asserts nothing useful

A `duplicate` or `covered` verdict names the covering test and is proved for each deleted test: break the behaviour
on purpose in a scratch change and show that the covering test fails. Line coverage alone is not proof. Before calling
something outdated, search the open goals (Planning, Todo, InProgress, Blocked) for planned use.

Look hard at: large seed sweeps, "two fresh runs end equal" tests repeated per scenario, resume-equals-uninterrupted
tests repeated per feature, benchmarks and picture outputs that run in the gate, and the self-tests of the check
scripts, which take about 8 minutes in every full run although those scripts rarely change.

### 3. Choose a solution and build it

Compare at least these, each with its measured or calculated saving and what it risks, then build the winners in order
of saving per effort:

- the prunings and cheaper versions from part 2;
- splitting the few very long tests so that they spread over all workers;
- running steps at the same time that do not compete for the same cores or build directory;
- running hosted tests in several host processes, or moving those that need no app host to the package tests;
- making the ThreadSanitizer replay smaller, or building it incrementally;
- running a script self-test only when the scripts it covers changed;
- avoiding repeated Release builds of the same sources.

One commit per independent change, so each can be reverted alone. Work that is too large for this goal becomes a
follow-up goal with its measured saving.

### Decisions already made

- The first merge gate runs every automated test that is in the suite. Do not make it faster by selecting a subset or by
  moving tests to a tier the gate skips. Shrink the suite or make it cheaper instead. If a proposal needs an exception to
  this, such as skipping a self-test whose scripts did not change, or moving a sweep to the periodic check of `main`,
  do not build it: put it to the owner with its saving. This is about how the gate works, never about whether a test
  is worth keeping.
- Fable's verdicts are final and are carried out in this goal without asking the owner. This includes deleting
  `low value` tests and `cheaper` versions that check less than before (for example fewer seeds). `duplicate` and
  `covered` deletions still need the proof above; if it fails, Fable decides again with that result.
- The audit records, for each `low value` deletion and each version that checks less, Fable's reason, the saving and
  what would no longer be caught.
- Determinism, replay, save and resume, and thread-safety guarantees each keep at least one test that fails when they
  break.

Out of scope: game behaviour, save format, and weakening an assertion or a time limit to make a test pass.

## Acceptance

- [ ] `docs/test-suite-audit.md` holds the before and after step tables, the ranked slow tests with their cause, the
      verdict per class (and per test where required), and the comparison of solutions. The full per-test tables are
      committed beside it as TSV.
- [ ] Every verdict was given by a Fable subagent, and no question about the value of a test is put to the owner.
- [ ] Every deleted test is listed with its verdict, Fable's reason and, for `duplicate` and `covered`, the covering test and the
      deliberate break that proved it.
- [ ] `checks.sh --full` is timed before and after on the same quiet machine, at least 3 runs each. Target: at most half
      the starting time. If it is missed, `## Result` says what the remaining time is and which follow-up goal or owner
      decision would remove it.
- [ ] No test is lost by accident: the test count before, minus the listed deletions, plus the listed additions, equals
      the count after. `Tests/skip-list.tsv` and the test inventory are current.
- [ ] Follow-up goals are filed for work not done here, and `swiftpm-run-file-cache` is updated.
- [ ] All checks pass with no new warning; scenario fingerprints and save bytes are unchanged.
- [ ] If a change to how the gate works needs the owner, `## Result` ends with that one question; otherwise with none.

No showcase scenario: nothing visible or behavioural changes.

## Result

Fable judged 392 tests and 14 script self-tests. The record is `docs/test-suite-audit.md`.

| outcome | tests | saving |
|---|---|---|
| deleted (21 package, 1 hosted) | 22 | 271.2 summed per-test s in the baseline run |
| made cheaper | 16, and 1 in part | 352.8 to 158.1 summed per-test s, baseline to after |
| kept | 330 | none |
| verdict deferred | 23 | none yet; they took 1096.1 summed per-test s in the baseline run |

Summed per-test seconds are not wall time: the unit runner runs several test processes at once. Among the script
self-tests, some cases of three are cheaper; the rest is kept.

This delivery does not show that the gate got faster. No wall-time saving is measured, and the half-time target is not
judged.

`checks.sh --full` also runs its last test steps in three lanes (hosted tests then ThreadSanitizer tests, the runner
self-test, the other script self-tests), builds ThreadSanitizer as its own step, and takes one sample in the lighting
benchmarks.

Held files: the classes in files that `boss-arena-daily-seeds` changes are not judged or, where a verdict came with a
batch, not carried out. They wait for that goal, and `test-suite-fable-verdicts` carries them with the batches not
reached, the classes under 5 s and all 23 deferred verdicts.

One speed change was reverted because it saved nothing: the three tests of `WandLightDarkCaveTests` sharing one play.
The unit runner puts them in separate processes, so each still played the scenario. Their verdict is deferred. The
after run still had the change.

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
evidence. `--full` had not run on the fix when this was written. The first checks of the merge run have to be
`checks.sh --full`, ThreadSanitizer replay included; that run is the gate proof.

Original criteria not met:

- `checks.sh --full` timed before and after on the same quiet machine, 3 runs each, target at most half: not done,
  UNVERIFIED. All measuring was on a loaded machine, against the scope's rule not to start then.
- Every verdict carried out in this goal: 23 are deferred.
- A verdict per class, and per test in a class of 5 s or more: not met. The 27 held batches of classes of 5 s or more,
  the 9 free batches not reached, the 416 classes under 5 s (4,471 tests) and `HeadlessWatchdogTests` have no verdict.
  `test-suite-fable-verdicts` carries them.
- `swiftpm-run-file-cache` is already merged and its file is not edited. Its effect is recorded in the audit, and
  `swiftpm-run-world-grouping` carries the note.

Times (loaded, indicative only, and not comparable): 3575 s before (baseline run on 0.474.0, 2026-12-29, serial, load
not recorded); 4192 s after (the after-run tree, load 81.87 before the command and 50.84 after it). The after time is 1373 s of
builds, 1000 s of unit tests, 1621 s of lanes and 198 s of other steps. What would cut it:
`test-suite-overlapping-builds` (builds), `test-suite-fable-verdicts` and `swiftpm-run-world-grouping` (unit tests),
`starting-run-cache-hosted` and `test-suite-hosted-shards` (hosted tests, the longest lane).
`test-suite-quiet-timing` measures the whole.

Lane saving: size UNVERIFIED. The lane group took 1621 s; the same steps took about 1766 s before, after verdict
savings and without the ThreadSanitizer build, which is now its own step before the lanes. That is lower, so the lanes
stay. The build itself took 632 s against about 395 s before (from the goal's spec; source log not kept), so build and
lanes together were not faster in this run (2253 against about 2160 s). Both runs were loaded or of unknown load.
`test-suite-quiet-timing` measures the lanes and removes them if there is no gain.

Tests: 5380 XCTest unit tests minus 21 deletions is the 5359 of the after run (5352 passed, 7 skipped); 67 Swift
Testing tests before and after; 1152 hosted tests minus 1 is 1151. Sources and scenario fingerprints are unchanged.

Product owner rulings at acceptance: the "no process survives a signal" criterion is not met and is waived for this
delivery only; the gap stays a known defect. The lanes stay, because the steps that overlapped took 1051 s against about
1354 s one after another before (baseline load unknown), a comparison that does not use the 395 s build figure; the size
of the saving is UNVERIFIED. The UI catalog commit stays although no time saving is shown: it carries out a Fable
verdict, builds the catalog once instead of twice and loses no coverage.

Known gaps:

- "No process survives a signal" does not hold. It was observed on the `--scripts` lanes: SIGTERM to the whole process
  group under load left three fake processes alive. `--full` uses the same lane and stop code, and
  `scripts/stop-lanes.py` documents the limit for every mode ("Not covered"). The self-test runs that case only on
  `--full`'s lanes. `test-suite-quiet-timing` carries it. The `kill_trees` fix removes one demonstrated way a process
  survives, a `ps` that fails or stalls. It does not show that this sighting had that cause, so the limit stands. The
  product owner asks the next planning pass to split this gap into its own small tooling goal and do it first; the fix
  needs no quiet machine.
- `scripts/build-limit.py` still says "its process tree was killed" when both process-table readers fail; `kill_trees`
  prints an `error:` line as well. 7e64d0101 already built part of `Goals/Todo/kill-trees-fallback-survivor.md`: the
  second process-table reader, in process, and the `kill-trees-stuck-ps` and `kill-trees-no-table` cases (and made
  `kill-trees-missing-ps` require the whole tree dead). Left of it: the `build-limit.py` message and its case, the
  README paragraphs on `kill_trees`, and returning the fallback's reason from `kill_trees` (it is only printed).
  `Goals/Todo/run-unit-tests-kill-fallback-survivor.md` still credits that reader to the unbuilt goal. A later
  refinement has to update the text of both goals. The product owner asked for a note in each at acceptance; this pass
  added none, because its instructions forbid editing another goal's file. For the first: the in-process fallback, the
  `ps` line, and the `kill-trees-missing-ps`, `kill-trees-stuck-ps` and `kill-trees-no-table` criteria are met. For the
  second: the reader exists as `libproc_table` and `process_tables` in `scripts/hosted-test-watchdog.py`.
- `README.md` is out of date on the lanes, the separate ThreadSanitizer build, `NOIRPX_BENCHMARK_GATE` and what
  `--rerun` builds (`boss-arena-daily-seeds` holds the file; `test-suite-fable-verdicts` carries that fix and the
  product owner asks for it first). Its list of
  `kill_trees` self-test cases also lacks the stuck-from-the-start and no-table cases; those fall under
  `kill-trees-fallback-survivor`.

Not verified:

- No wall time saving, and no timing on a quiet machine.
- No iOS test run beyond the gate's iOS Simulator build.
- No deliberate break for the hosted assertion that the screen is `.playing` after dig-to-exit, or for the three new
  checks of the checks build gate self-test.
- Peak memory of the ThreadSanitizer tests in a lane.
- `stop-lanes.py` when `ps` fails, and the lane message "failed before its first step".
- No log of a `--rerun` or `--scripts` run on the final code commit.

Follow-ups: `test-suite-fable-verdicts`, `test-suite-quiet-timing`, `test-suite-overlapping-builds`,
`test-suite-hosted-shards`.

---
id: starting-run-cache-hosted
title: Reuse freshly generated starting runs in the hosted tests
status: inprogress
priority: 5
epic: performance
depends: [starting-run-cache]
blocked-by: []
areas: [sim-engine, simulation-worker, app-host, tests-infra]
runner: claude
complexity: 8
---

## Why

The hosted tests generate the same starting worlds over and over: 586 worlds
in one suite run, from only 58 distinct inputs. The project owner asked for
world generation that returns a fresh world, takes a seed and a skip-cache
flag, and keeps at most 10 worlds, dropping the least recently used one beyond
that. The project owner wants this goal at high priority.

An exploration and an independent review measured a prototype. Release build,
whole hosted suite, one run each, on a loaded machine, before the generator
hoist:

| Hosted suite | Cache off | Cache on (10 worlds) |
|---|---|---|
| Test time | 1343 s | 667 s |
| Worlds generated | 586 | 82 (505 hits) |
| Tests / failures | 1131 / 0 | 1131 / 0 |

Caveats:
- One run each, so there is no spread. The cache-on run also served tests that
  must not use the cache (Scope 3), so the delivered saving will be smaller.
- A saving for the SwiftPM tests is unproven: no cache-off run was made, and
  `run-unit-tests.py` splits the tests into short processes that share nothing.
- Hits by cache size, replaying the recorded requests: 5 worlds 483, 10 worlds
  505, 20 worlds 513, unlimited 529. Ten is enough.

## Starting point

- Unfinished work is on branch `agent/starting-run-cache-wip`. It is
  unreviewed and unverified, and is never merged as it is. It holds
  `StartingRunCache.swift`, edits to `CaveRun.swift` and `Simulation.swift`,
  two SwiftPM test files, two `docs/interfaces/` edits and an edit to
  `scripts/phased-replay-gate.sh`. It has no host opt-in, hosted test changes
  or measurements.
- The generator hoist is already on `main` (goal `starting-run-cache`).
- The architecture spec is approved. Its decisions are written into Scope:
  the cache key, opt-in only with the game passing no cache, the two skip
  reasons for hosted tests, arena-failure injection bypassing the cache, and
  SwiftPM tests staying uncached.

### Opt-in list from the approved spec

The cache is off unless a construction passes it. Test helpers take a parameter
defaulting to the shared test cache; a test that must skip passes nil with a
one-line reason. Line numbers are from `ba0a83386`, file names are in
`AppleHostTests/`. Re-read each test: a use may become a skip, never the
reverse.

- Opt in (skips in brackets): `LevelCompleteTransitionTests` `makeModel`
  [`testExitShaftEndsWithItsRunGeneration`, `assertSameRun` users];
  `SimulationWorkerInputTests` `startedWorker`
  [`testOutOfRangeHorizontalMovesAsUnitStepInACaveRun`,
  `testBlockedAttackStartsNoCastInACaveRun`,
  `testQueueAndSnapshotNeverApplyOneActionTwice`];
  `GameModelInputAdapterTests`; `GameModelTitleScreenTests` class
  `RunLoadTransitionTests` helper only (:1235); `SanctuaryPerkHostTests`;
  `RunSavePermadeathHostTests` (`makePumpedModel` and :219);
  `WandAssemblyHostTests`; `AudioOcclusionLiveWiringTests`
  [`testOcclusionSinkDoesNotChangeTheRunState`]; `PaintStrokeWorkerTests`
  [`testOutOfRangeBrushRadiusActsAsTheNearestLegalRadius`];
  `RestartKeepsRunModifiersTests`; `CraftingDeliveryTests`;
  `GameModelStingerTests`; `DailyRunTests` `makePumpedModel` only;
  `HostPhasedScheduleTests`
  [`testAdvancingAndCommandsMutateTheRunWithoutCopyingItsStorage`,
  `testOneAndFourWorkersPublishIdenticalSnapshots`]; `LevelBuildFailureTests`;
  `ReplayRecorderHostTests` [`testRecordingDoesNotChangeTheCaveRun`].
- Stay uncached: `GameModelTitleScreenTests` helper at :69, `MetalRendererTests`,
  `WitchMetalTests`, `GameModelMusicTests`, `GameModelDisplayStateTests`,
  `LightingFrameRingTests` (they observe a build in flight or compare two
  models); `WorkerTimingTelemetryTests`, `PublishedBundleRetentionTests`
  (timing and lifetime); `RunLoadOffMainHostTests` (restore);
  `HeadlessHostTests`, `HeadlessStateRouteTests` (`HeadlessHost` builds its own
  `GameModel` and stays unchanged); `StreamedRunHostTests` and every other
  hosted file.

## Scope

The cache lands in its own commit or commits, with no generator change, so it
can be reverted alone.

### 1. The cache

Add `StartingRunCache` to `Sources/SimulationCore/Session/`, state inside a
`Mutex`:

```swift
public final class StartingRunCache: Sendable {
    public init(capacity: Int = 10)
    public func run(seed: UInt64, width: Int = 1024, height: Int = 512, level: Int = 1,
                    biomeConfig: CaveBiomeConfig? = nil, modifiers: RunModifiers = .none,
                    schedule: SimulationSchedule = .singleWorker, skipCache: Bool = false,
                    progressCallback: (@Sendable (SimulationProgress) -> Void)? = nil) throws -> CaveRun
}
```

- **What is stored:** the finished fresh `CaveRun`. It is at tick 1, not
  tick 0. Storing the run rather than the generated `CaveWorld` is decided: it
  saves more, since generation was only about 55% of the cost of a fresh run.
- **A method, not an init:** `CaveRun` has `public let maxHealth: Int =
  CaveRun.baseMaxHealth`, so an init cannot assign `self = cached`. Do not
  change `maxHealth` for this.
- **Key:** (seed, width, height, level, resolved biomeConfig, modifiers,
  schedule), every input that affects the result. `.singleWorker` and
  `.phased(workers: 1)` are the same schedule value. Resolve the config first:
  `biomeConfig ?? CaveBiomeRoster.config(forLevel: level, height: height)`. An
  `Equatable` struct and a linear scan over at most 10 entries is enough;
  nothing needs to become `Hashable`.
- **Detached copy, required for thread safety:** plain struct copies of a run
  share `ChunkTable` and `SnapshotCache`, whose non-mutating `snapshot` getter
  writes the cache, and `Simulation` is documented as not `Sendable` ("A value
  and its unmutated copies must stay on one thread"). Take the copy **under the
  lock**, both when storing and when serving. The caller of a miss must not
  share storage with the stored entry either. The prototype's detach, modelled
  on `Simulation.makeChunkStorageUnique()`, does not count in
  `storageCopyCount`:

  ```swift
  chunkTable = ChunkTable(slots: chunkTable.slots.map { $0?.independentCopy() },
                          overflow: chunkTable.overflow.mapValues { $0.independentCopy() })
  snapshotAssemblyCache = SnapshotCache()
  phasedScratch = nil
  ```

- **Locking:** look up and copy under the lock, generate outside it. Two
  simultaneous misses both build; the first stored wins. Thrown errors are
  never cached.
- **`skipCache`** neither reads nor stores.
- **Progress:** a hit replays the events a fresh build sends, in order:
  worldGen 0 to 4 of 4, then creaturePlacement 0 to 2 of 2, with the same
  texts.
- **Arena-failure injection** (`forcesArenaPlacementFailure`) bypasses the
  cache entirely.
- `nextLevel`, `exitSanctuary` and `restore` stay uncached.

### 2. Opt-in from tests only

`GameModel`, `SimulationWorker` and its private `CaveRunSession` (also where
the worker rebuilds the session) take an optional cache, default nil. **The
game passes none.** Perks and boss-arena placement act on the returned copy.
Hosted tests share one cache per test process and opt in per test.

### 3. Which tests may use the cache

A hosted test skips the cache if either holds:
- **It builds the same inputs twice in order to compare the two.** Otherwise it
  compares a world with a copy of itself. Two fresh builds also differ in
  Dictionary iteration order while copies share it, so a cached pair can hide
  order-dependent bugs.
- **It observes a build in flight on a running simulation thread.**

Decide per test, not per class. The review named tests the exploration had
missed. **Read each one before deciding**, and record the verdict. Line numbers
are from `e4b8bd6a0`.

Hosted, review omission 2:
- `AudioOcclusionLiveWiringTests.testOcclusionSinkDoesNotChangeTheRunState` (:395)
- `SimulationWorkerInputTests`: `testOutOfRangeHorizontalMovesAsUnitStepInACaveRun`
  (:88), its `...InAStreamedRun` counterpart (:94),
  `testQueueAndSnapshotNeverApplyOneActionTwice` (:345)
- `PaintStrokeWorkerTests.testOutOfRangeBrushRadiusActsAsTheNearestLegalRadius` (:181)
- `LevelCompleteTransitionTests`: users of `assertSameRun` (helper :896, calls
  :926, :945, :959)
- `RestartKeepsRunModifiersTests.testReplayHeaderModifiersMatchRunModifiers_RestartSameSeed` (:173)
- `RunLoadOffMainHostTests` near :176 (compares worker and slot-worker digests)

Hosted, also to check: `HostPhasedScheduleTests`, `ReplayRecorderHostTests`,
`LevelBuildFailureTests`, `StreamedRunHostTests` (counts storage copies).

SwiftPM, review omission 3 (they stay uncached; the verdicts are recorded now
so nobody opts them in later by mistake):
- `CaveRunLevelTransitionTests` :69, :156
- `CaveRunTests` :233, :337, :362, :713, :973, :1205, :1338
- `CrawlerTests.testSpawnGenerationDeterministicAndValid` :154, and :300
- `BiomeRegistryTests` digest stability :299, :321, :341, :363
- `WorkerInputDeterminismTests` :118, :179
- `ReplayPlayerTests`
- `PlayerStatusReplayTests` :57, :85, :107, :148
- `WitchHatRunTests` :277
- `UICatalogTests.testRenderingTwiceGivesIdenticalBytes` :28
- `CreatureRosterBreadthTests.testSameSeedRunsMatchAtEveryLevel`,
  `BossRunTests.testFightIsTheSameForEveryWorkerCount`,
  `SimulationStorageCopyCostTests`

### 4. Out of scope

- Disk persistence: loading cost 63% of the CPU of generating, only 24 of 82
  misses followed an eviction, and a stale file could hide a generator change.
- Use by the game, and by `HUDRender` (its repeats cost about 1 s in total).
- SwiftPM adoption. The SwiftPM tests stay uncached. If a cache-off and a
  cache-on run of the same build show a saving, report the figures and propose
  a follow-up goal.

### Exploration material

Everything needed is in this file and on the side branch. The originals are
gitignored and vanish if that worktree is pruned; use them if still there.
Under `/Users/nora/Noirpx-worktrees/world-cache-explore/.goal/`:
`world-cache-findings.md`, `world-cache-review.md`, `world-cache-estimate.md`,
and `prototype/` (`WorldCachePrototype.swift`, its tests, `tracked.patch`). The
prototype is reference, not code to land as is: write the final names and tests
afresh.

Where the exploration and the review disagree, follow this file.

## Acceptance

Cache, each with a test:
- [x] Holds at most 10 runs; the 11th input drops the least recently used one,
      and a hit counts as a use.
- [x] `skipCache` neither reads nor stores.
- [x] Changing any single key field misses; a nil config and the same config
      passed explicitly share an entry.
- [x] A copy equals a fresh build for 300 ticks on six varied configurations
      (size, level, modifiers, worker count). Compare digest and save state:
      `sessionDigest` leaves out pickups, gold, carried parts, hazards and most
      wand state. Hardcore runs cannot be saved; compare their digest only.
- [x] Changing one returned run affects neither the stored entry nor another
      copy.
- [x] A hit sends the same progress events as a fresh build.
- [x] Arena-failure injection bypasses the cache; a thrown error is not cached.
- [x] A test shows the game's default construction has no cache.
- [x] A concurrency test (8 threads taking and ticking copies, single and
      phased schedules) is kept in the suite and reports 0 warnings under
      Thread Sanitizer.

Tests that use it:
- [x] `## Result` has a table with every test named in Scope 3: uses, skips or
      stays uncached, with a one-line reason from reading it. Any other hosted
      test that builds the same inputs twice to compare them, or observes a
      build in flight on a running simulation thread, skips too.
- [x] No test's assertions are weakened to accommodate the cache.

Measured and checked:
- [x] Hosted suite before and after on the same Release build: wall time,
      worlds generated, hits, failures, and machine load. State how many runs
      each.
- [x] Hosted peak memory re-measured with the cache on, from
      `.build/checks-logs/hosted-memory.tsv`. `NEEDED_MB` in
      `scripts/memory-headroom-gate.py` (3072 = 1934 measured + 1138 margin) is
      set from the new peak with the same margin, with its README line and
      `scripts/test-memory-headroom-gate.sh` updated to match; or `## Result`
      shows why it stays. Expect up to about 241 MiB for ten 1024x512 worlds.
- [ ] All unit and hosted tests pass in Release; the macOS and iOS builds
      succeed with no new warning. (Seven tests already failed in Debug on
      `e4b8bd6a0`: 4 allocation counts, 1 watchdog CPU limit, 2 biome registry
      traps. The checks use Release.)
- [x] The files in `Tests/ScenarioFingerprints/` are unchanged by this goal.
- [x] The macOS app launches muted and starts a run as before.
- [x] README or test docs say how a test opts in and when it must skip.

No showcase scenario: nothing visible or behavioural changes.

## Result

Hosted tests can share the ten most recently used starting cave runs. Each start
gets a detached copy, so no test can change another's world. The hosted suite
uses 26 % less CPU time and generates 44 % fewer worlds. The game passes no cache
and behaves as before.

### Which tests take the shared cache

Every hosted test not named here passes no cache and stays as it was. Within a
class that opts in, only the tests listed as skipping pass nil.

| Test | Verdict | Reason |
|---|---|---|
| `LevelCompleteTransitionTests` | uses | compares no two builds of the same inputs |
| `LevelCompleteTransitionTests.testExitShaftEndsWithItsRunGeneration` (the only user of `assertSameRun`) | skips | compares two runs of the same inputs |
| `SimulationWorkerInputTests` | uses | compares no two builds of the same inputs |
| `SimulationWorkerInputTests.testCommandsAndHeldCastStillApply`, its held and idle cast pair | skips | compares two runs of the same inputs |
| `SimulationWorkerInputTests.testOutOfRangeHorizontalMovesAsUnitStepInACaveRun` | skips | compares two runs of the same inputs |
| `SimulationWorkerInputTests.testOutOfRangeHorizontalMovesAsUnitStepInAStreamedRun` | not affected | starts no Cave Run |
| `SimulationWorkerInputTests.testBlockedAttackStartsNoCastInACaveRun` | skips | compares two runs of the same inputs |
| `SimulationWorkerInputTests.testQueueAndSnapshotNeverApplyOneActionTwice` | skips | compares two runs of the same inputs |
| `AudioOcclusionLiveWiringTests` | uses | compares no two builds of the same inputs |
| `AudioOcclusionLiveWiringTests.testOcclusionSinkDoesNotChangeTheRunState` | skips | compares a run with the sink and one without |
| `PaintStrokeWorkerTests` | uses | compares no two builds of the same inputs |
| `PaintStrokeWorkerTests.testOutOfRangeBrushRadiusActsAsTheNearestLegalRadius` | skips | compares digests of two runs of the same inputs |
| `RestartKeepsRunModifiersTests`, with `testReplayHeaderModifiersMatchRunModifiers_RestartSameSeed` | uses | compares a header with its own run, not two builds |
| `HostPhasedScheduleTests` | uses | compares no two builds of the same inputs |
| `HostPhasedScheduleTests.testAdvancingAndCommandsMutateTheRunWithoutCopyingItsStorage` | skips | counts storage copies |
| `HostPhasedScheduleTests.testOneAndFourWorkersPublishIdenticalSnapshots` | skips | compares builds that differ only in worker count |
| `ReplayRecorderHostTests` | uses | compares no two builds of the same inputs |
| `ReplayRecorderHostTests.testRecordingDoesNotChangeTheCaveRun` | skips | compares a recorded and an unrecorded run |
| `LevelBuildFailureTests` | uses | the failing build is a later level, which is never cached |
| `GameModelInputAdapterTests`, `SanctuaryPerkHostTests`, `RunSavePermadeathHostTests`, `WandAssemblyHostTests`, `CraftingDeliveryTests`, `GameModelStingerTests` | uses | compares no two builds of the same inputs |
| `RunLoadTransitionTests` (helper `makeModel(_:)`) | uses | saved and loaded runs are compared with their own save |
| `DailyRunTests` (helper `makePumpedModel`) | uses | asserts the seed and modifiers of one run |
| `StartingRunCacheHostTests` | own caches | tests the cache itself |
| `RunLoadOffMainHostTests.testLoadRunFromSlotLoadsLikeLoadRun` | stays uncached | compares the digests of two workers |
| `StreamedRunHostTests` | stays uncached | counts storage copies, streamed runs |
| `GameModelTitleScreenTests`, `MetalRendererTests`, `WitchMetalTests`, `GameModelMusicTests`, `GameModelDisplayStateTests`, `LightingFrameRingTests` | stays uncached | watch a build in flight or compare two models |
| `WorkerTimingTelemetryTests`, `PublishedBundleRetentionTests` | stays uncached | measure timing or object lifetime |

The package tests of Scope 3 stay uncached. Every one builds the same inputs
twice to compare the results, or counts storage copies, so a shared entry would
compare a world with its own copy: `CaveRunLevelTransitionTests`,
`CaveRunTests`, `CrawlerTests`, `BiomeRegistryTests`,
`WorkerInputDeterminismTests`, `ReplayPlayerTests`, `PlayerStatusReplayTests`,
`WitchHatRunTests`, `UICatalogTests.testRenderingTwiceGivesIdenticalBytes`,
`CreatureRosterBreadthTests.testSameSeedRunsMatchAtEveryLevel`,
`BossRunTests.testFightIsTheSameForEveryWorkerCount` and
`SimulationStorageCopyCostTests` (at the lines Scope 3 lists).

### How it differs from Scope 1

- Arena-failure injection exists only on `CaveRun`'s internal initializer, which
  the cache does not call, so it bypasses the cache without a rule of its own.
- A hit replays the progress events recorded from the build that filled the
  entry, not a fixed list, so the two cannot drift apart.

### Hosted suite before and after

Four runs of the same Release build, two per setting, in the order off, on, on,
off. An environment switch in a throwaway copy of the branch turned the shared
cache off and counted worlds and hits; that code is not part of the branch. Each
run had 1154 tests and 0 failures. Other sessions kept the machine busy, so CPU
time of the test host is the fairer comparison.

| Run | Cache | Worlds generated | Hits | CPU time | Wall time | Peak memory | Load (1 min) at start, end |
|---|---|---|---|---|---|---|---|
| off-1 | off | 677 | 6 | 1110 s | 1137 s | 717 MB | 27, 14 |
| on-1 | on | 379 | 304 | 773 s | 819 s | 953 MB | 11, 56 |
| on-2 | on | 379 | 304 | 839 s | 878 s | 1052 MB | 25, 13 |
| off-2 | off | 677 | 6 | 1084 s | 1117 s | 680 MB | 43, 14 |

The mean CPU time falls from 1097 s to 806 s, 26 % less, with 298 fewer worlds
(44 %). The 6 hits with the cache off are the cache's own tests.

### Peak memory

The peak with the cache on is 1052 MB, the higher of the two runs. `NEEDED_MB`
is that plus the same 1138 MB margin: 2190. The old 1934 MB peak came from
`HeadlessStateRouteTests.testEveryRouteReachesItsScreen`, since split into ten
tests; none of the ten passes 783 MB in any of the four runs. The watchdog samples
memory every 2 s, so a shorter spike can be missed.

### Change beyond the scope

`scripts/simcore-layout.sh` read one modifier at most, so it saw no type in a
file that declares a `public final class` and rejected `StartingRunCache.swift`.
It now reads any number. That showed a second top-level type in
`MovedTracker.swift`, its private recording buffer, which is now nested there.

### Checks outside the merge run

On the final code, before the last assertions in
`StartingRunCacheHostTests.testDefaultConstructionGeneratesEveryRun` were added:

- The iOS Simulator build succeeds with no new warning.
- `scripts/phased-replay-gate.sh --tsan` passes with 0 ThreadSanitizer warnings,
  the cache's concurrency tests included.

Before the layout and memory limit changes, `scripts/checks.sh --ios` built macOS
and iOS with no new warning and then stopped at its Debug unit tests. Three fail.
Run alone in Debug on `e1af4fd8b`, the commit this branch starts from, the same
three fail too (also named in
`Goals/Merged/0.401.0.audio-route-change-recovery.md`):

- `HeadlessWatchdogTests.testFiveThousandTicksIdleCaveCompletes`: 5480 ms here,
  4355 ms there, limit 4000.
- `PlayerStatusAllocationTests.testAdvancePlayerStatusesDoesNotAllocate` and
  `PlayerStatusConsequenceTests.testWaterContactStepDoesNotAllocate`: 600
  allocations in both, expected 0.

On the final code:

- `scripts/checks.sh --quick` passes in Release: 5301 XCTest passed, 54 skipped,
  0 failed; 67 Swift Testing passed; no new warning.
- `StartingRunCacheHostTests` passes in Release: 3 tests, 0 failures.
- The Release macOS app launches muted to its title, starts a cave run on seed 42
  through the title's buttons, and walks right and left on held keys, driven in
  headless mode. A muted windowed launch stayed open for 8 s.

### Unverified

- The full Release hosted suite on the final code had not run when this was
  written, so its acceptance item is unticked. The merge checks run it, and the
  goal cannot merge unless it passes. The measured runs were on an instrumented
  copy of the branch.
- The iOS build and ThreadSanitizer did not run again after the last seven test
  lines, and the merge checks leave both out.
- "As before" was judged against `docs/game-states.md`, not a build of the old
  code. No audio was measured, and the windowed launch was not captured.
- The saving was measured on a busy machine, two runs per setting. None is
  claimed for the package tests, which do not use the cache.

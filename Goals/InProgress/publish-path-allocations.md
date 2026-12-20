---
id: publish-path-allocations
title: Cut the remaining per-tick allocations on the snapshot publish path
status: inprogress
priority: 20
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine, simulation-worker]
runner: claude
---

## Why

After `snapshot-allocation-churn`, chunk arrays no longer churn. Each tick
still allocates about 137 KB (cave) and 142 KB (streamed) of other memory on
the `advance` + `snapshot` + `incrementalSnapshot` + drain path (app
retention). At 60 Hz that is about 8 MB/s of freed memory, the same kind of
churn behind the footprint growth. Tick time for that merge was also never
measured on an idle CPU.

## Scope

- Measure first: name every allocation source on the publish path above 1%
  of the bytes per tick (position dictionaries and sets in `snapshot`,
  projectile and debris arrays, incremental assembly).
- Remove or pool the largest sources. Keep snapshot contents, ordering,
  digest and save bytes byte-identical.
- Out of scope: the `advance` hot loop (`sim-allocation-free-tick`),
  RenderFrameBuilder, renderer memory.

## Acceptance

- Before changing code: median tick time including publish, current `main`
  vs `bbb49d84`, both scenes, at least 3 alternating runs on an idle CPU,
  load recorded. This closes the unverified tick-time criterion of
  `snapshot-allocation-churn`. A regression over 10% is reported and filed.
- `SimBenchmark --snapshot-churn` total bytes per tick (retention=app) drop
  by at least 50% in both scenes. Before and after numbers are in `## Result`,
  with every remaining source named.
- The guard gains a total-bytes budget of at most 110% of the new measured
  value. It runs in `checks.sh --full` and fails on the code before this goal.
- Golden, digest, determinism and fingerprint tests pass with no expectation
  changes.
- Tick time including publish is no more than 10% above the pre-change
  baseline (idle CPU, 3 alternations, load recorded), or is reported as
  unverified.

## Result

Verified assembled snapshot cache. `Simulation` keeps one `SnapshotCache`
(shared box) of `all`, `sortedPositions` and `keys`. Each `snapshot` build runs
an allocation-free check of the cached position set against the live chunks and
refreshes the cache only on a mismatch; an entry is rewritten only when its
storage identity differs (`ChunkSnapshot.sharesStorage`). `incrementalSnapshot`
only reads the cache. CaveRun's 11 `simulation.snapshot.tick` reads became
`simulation.currentTick`. The property `previousSnapshotCache` is now
`snapshotAssemblyCache`. New `SimBenchmark --snapshot-attribution` mode names
allocation sources per phase. The churn guard gained total-bytes budgets.
Decision block: PLAN.md.

Rejected: generation or stamp counters (break on shared-box copies); a
cross-thread pool (return order depends on timing); a new `all` representation;
`reserveCapacity` on temporaries; a dictionary ring (blocks spare reuse).

### Bytes per tick (`--snapshot-churn`, release, 240 ticks, `allBytesPerTick`)

App retention, three runs per side (`.goal/churn-base-{1,2,3}.txt`,
`churn-final-{1,2,3}.txt`):

| scene | before 1 / 2 / 3 | median | after 1 / 2 / 3 | median | change |
|---|---|---|---|---|---|
| cave | 139,661.33 / 139,653.87 / 139,648.47 | 139,653.87 | 129,457.80 / 129,502.13 / 129,486.43 | 129,486.43 | -7.3% |
| streamed | 161,712.30 / 161,719.40 / 161,710.70 | 161,712.30 | 78,761.10 / 78,804.50 / 78,747.30 | 78,761.10 | -51.3% |

Stress retention medians (informational): cave 217,713.97 -> 207,506.23;
streamed 259,272.47 -> 176,325.13. Chunk-array columns are unchanged.
The tester's separate single run (`.goal/tester-churn.txt`, not the "after"
figure): cave 129,417.67, streamed 78,751.63.

- Streamed target (<= 80,856.15): MET at 78,761.10 (-51.3%).
- Cave target (>= 50%, <= 69,826.94): NOT MET. The 50% cave target is not met;
  the cave drops 7.3%. The PO narrowed it to "every in-scope publish-path
  source over 1% removed", which holds: the stop rule (attribution.md) found
  12,568 B/tick in scope (9.0% of 139,664) and a projected floor of 128,928;
  the result is at that floor. The rest is the `advance` hot loop, out of scope.
- attribution-final.txt, cave: snapshot 400.13 B (0.31%), incrementalSnapshot
  552 B (0.43%), drain 0, retention 0, probe build 0 B (was 3,520 B).

### Remaining sources over 1% (attribution.md before, attribution-final.txt after)

Cave (total 129,462 B), all in `advance` (99.26%); shares of the final last
tick vary between ticks:

| source | size | share | follow-up |
|---|---|---|---|
| allocations on other threads (mean minus calling thread, estimate) | ~62,070 B (before ~71,844) | ~48% (before ~51%) | run-wrapper-per-tick-allocations |
| calling-thread small blocks before the build | 52,504 B (before 42,780) | ~41% (before ~31%) | run-wrapper-per-tick-allocations |
| `FixtureCharacter.bodyCells` (4 calls) | 9,600 B | 7.4% | run-wrapper-per-tick-allocations |
| advance tail after the build | 5,272 B (before 2,872) | ~4% (before ~2%) | run-wrapper-per-tick-allocations |

Streamed (total 78,811 B):

| source | size | share | follow-up |
|---|---|---|---|
| one copy of the `all` dictionary (204 chunks) | 32,896 B | 41.7% | snapshot-dictionary-copy-floor |
| advance small blocks before the build | 15,900 B (before 15,836) | 20.2% | run-wrapper-per-tick-allocations |
| creature and hazard work after the build | 12,520 B (before 12,440) | 15.9% | run-wrapper-per-tick-allocations |
| first block of `StreamedRun.advance` | 8,832 B | 11.2% | run-wrapper-per-tick-allocations |
| `FixtureCharacter.bodyCells` (3 calls) | 7,200 B | 9.1% | run-wrapper-per-tick-allocations |

### Guard

Budgets (app retention only): cave 142,452, streamed 86,684 B/tick, each 110% of
the three-run maximum (129,502.13 / 78,804.50). Not loosened. On the pre-change
code (`.goal/guard-prechange.txt`) the run exits 1: streamed app FAIL (161,730.07
vs 86,684). A cave line alone passes on old code (139,634.60 < 142,452) because
the cave drop is only ~7%. `merge-goal.sh` runs `checks.sh --full` first.

### Tick time (median `medianTickNs`, app retention)

The bbb arm is bbb49d84 with the 74db414c0 `SimBenchmark` overlay (labelled
assumption: bbb49d84 has no churn mode). Idle-CPU condition UNVERIFIED for every
row: load was never idle.

Pre-change main (64d80e7e7) vs bbb (`.goal/timing.md`), 3 alternating runs, load
3.2 to 3.8 (1 min) in every run:

| arm | cave | streamed |
|---|---|---|
| main | 218,709 | 194,416 |
| bbb | 212,000 | 156,583 |
| 74db | 210,959 | 161,042 |
| main vs bbb | +3.2% | +24.2% |

Final (`.goal/timing-final.md`), 4 alternating rounds, load 5.61 down to 2.72
(round 1 at 4.0 to 5.6, rounds 2 to 4 at 2.7 to 3.7), median of rounds 1-4:

| arm | cave | streamed |
|---|---|---|
| FINAL (150f8fd7d) | 214,521 | 181,813 |
| HEAD-before (64d80e7e7) | 222,250 | 193,229 |
| bbb | 206,980 | 160,021 |
| FINAL / HEAD-before | 0.965 | 0.941 |
| FINAL / bbb | 1.03 to 1.04 | 1.113 to 1.136 |

The goal does not slow the tick. Streamed FINAL/bbb is over 1.10 because of a
regression already on `main` (HEAD-before is +21 to +24% over bbb), not
bisected, filed as `streamed-tick-time-regression`.

### Tests

- Two edits to existing tests: `testOnlyTheAppRetentionLineOfSnapshotChurnIsBudgeted`
  now expects `budget=none allBytesBudget=- verdict=info` (the churn line gained
  a field), and a comment-only edit in `CopyOnWriteSnapshotTests.swift` (~68-70)
  about the removed tick guard. Neither is a golden, digest, determinism or
  fingerprint expectation; `Tests/ScenarioFingerprints` is unchanged.
- New `SnapshotAssemblyCacheTests`; `testRepeatedCleanBuildAllocatesNothing`
  skips in debug builds (listed in `Tests/skip-list.tsv`) and ran in the release
  runs. tester-focused: 749 passed, 19 skipped. `checks.sh --quick`: xctest
  4132 passed, 48 skipped; swift-testing 65 passed; replay gate ok; three
  warning gates 0 warnings.

### Behavior change

A write after the dirty-drain inside an already-built tick now publishes fresh
content (the old code could keep a stale entry). No consumer depended on it.

### Exemptions

No showcase scenario: perf-only pass (exempt).
QA skipped: diff touches no AppleHost/, Noirpx.xcodeproj/, Sources/GamePresentation/ or .metal files.

### Not verified

- Absolute tick time on an idle CPU.
- The guard has not run in `checks.sh --full` yet.
- Main moved 22 commits past the merge base (including
  `StreamedWorldGenerator.swift`): after the rebase the streamed bytes or
  fingerprints could shift. A guard or fingerprint failure then is a stop, not a
  budget edit.
- iPhone and device memory, timing and app footprint: not measured.

### Follow-ups (Goals/Todo)

- `streamed-tick-time-regression`: find and fix the streamed tick-time rise on
  `main`. Run this first.
- `run-wrapper-per-tick-allocations`: per-tick allocations in
  `Simulation.advance` and the run wrappers.
- `snapshot-dictionary-copy-floor`: the per-tick copy of the `all` chunk
  dictionary (32,896 B, ~42% of streamed).

`Goals/Todo/simulation-copy-shared-state.md:29` still names
`previousSnapshotCache` (another goal's file, left alone). This goal's `## Why`
figures (137 / 142 KB) were stale against the measured 139.7 / 161.7 KB.

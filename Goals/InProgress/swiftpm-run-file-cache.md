---
id: swiftpm-run-file-cache
title: Make SwiftPM tests faster by better scheduling and by sharing generated worlds
status: inprogress
priority: 5
track: tooling
depends: [starting-run-cache]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
complexity: 7
---

## Why

The project owner wants faster tests, and wants the gap explored that the
non-hosted (SwiftPM) tests cannot share generated worlds between their
processes. The owner did not ask for files; the id is historical.
`starting-run-cache` builds the in-memory cache and only opts hosted tests in.

Known from a review of the runner and the logs of five Release runs. Every
saving below is simulated; nothing was built or run for it:
- `scripts/run-unit-tests.py` records a skipped test at about 0.001 s. After a
  quick run, the next slow-tier run in that worktree treats the slow tests as
  free, packs them into large batches and starts them last. Simulated step:
  1178-2273 s as now, 800-1108 s with skipped tests run first and alone.
- Tests of 3 s or more run alone, so each long `BossArenaGenerationTests` test
  rebuilds the 12 worlds of its class fixture.
- After the generator hoist of `starting-run-cache`: grouping tests by world
  saves about 44-57 s; free sharing between all processes, the ceiling, about
  77-103 s.
- XCTest runs the tests of one process one by one, so one process is much
  slower, and moving the suite to Swift Testing is not wanted here.

## Scope

In this order, one commit each:

1. **Runner estimates.** A skipped test's duration is never used as its
   estimate; such tests run alone and first. Add a self-test for a quick run
   followed by a slow-tier run.
2. **Shared fixtures.** Tests that share a costly static fixture form one
   batch, starting with `BossArenaGenerationTests`. The per-test CPU and wall
   limits still hold.
3. **Group by world.** Opt SwiftPM tests into `StartingRunCache` one by one,
   with the skip rule and verdicts of `starting-run-cache` (Scope 4). The cache
   logs the keys each test used beside the timings file; the runner batches by
   key, capped at about 120 s. Tests without a key are packed as now.
4. **Explore sharing between processes.** Time, without adopting it, a format
   that carries the generated terrain, held in shared memory (`shm_open` or a
   mapped file), against generating. A live Swift world cannot be shared, so
   readers rebuild their objects from bytes. The existing save format
   regenerates the terrain on restore (549 of 1654 ms CPU after the hoist) and
   does not count; decoding alone measured 95 ms.

Build sharing between processes only if step 3 leaves at least 30 s of wall
time in repeated generation and the step 4 format loads in under a quarter of
the time of generating. If both hold, propose it as a follow-up goal.

Any such sharing, then or later, must never serve a world built by other code,
must tolerate concurrent writers and must fail loudly on a damaged entry.

## Acceptance

- [ ] The SwiftPM step is timed on one build before and after each of steps
      1-3, at least 3 runs each, with machine load stated. A step that saves
      nothing measurable is dropped and said so.
- [ ] Self-tests cover steps 1 and 2; no test is lost or run twice.
- [ ] Step 4 figures (size, write, load, generate; CPU and wall) and the
      decision on sharing are in `## Result`.
- [ ] All checks pass; no new warning; iOS and macOS builds succeed.

No showcase scenario: nothing visible or behavioural changes.

## Result

**Delivered:** step 1 (a test skipped in the previous run is run alone and first). **Not delivered:** step 2
(boss arena fixture batch) was built, timed and dropped; step 3 is deferred because `StartingRunCache` is not
on main and moved to `swiftpm-run-world-grouping`; step 4 was measured only.

**Step 1 missed its keep rule** (fixed before the data: slow wall lower than main in all 3 rounds). Step 1
minus main: -296, -941, +555 s. It is kept by a product-owner waiver made after seeing the data. The project
owner was told and had not answered. Undo: revert `9571bb14c`, then remove the `mark_case` block and the
`crash-setup` fixture mode from `scripts/test-run-unit-tests.sh` (added in `734d026f7`), or the self-test fails.

Arms: A main, B step 1, C steps 1+2. Rows are in run order; load is the 1-minute figure.

| Tier | Round | Arm | Wall s | CPU s | Processes | Load start | Load end |
|---|---|---|---|---|---|---|---|
| slow | 1 | A | 1435 | 2673.6 | 443 | 43.8 | 49.5 |
| slow | 1 | B | 1139 | 2636.0 | 503 | 46.0 | 85.1 |
| slow | 1 | C | 822 | 2592.2 | 497 | 78.8 | 91.3 |
| slow | 2 | B | 789 | 2647.3 | 503 | 91.7 | 104.4 |
| slow | 2 | C | 1077 | 2667.2 | 497 | 96.4 | 108.8 |
| slow | 2 | A | 1730 | 2617.4 | 443 | 107.2 | 25.0 |
| slow | 3 | C | 1849 | 2591.1 | 497 | 23.7 | 148.7 |
| slow | 3 | A | 1414 | 2561.9 | 443 | 148.5 | 47.6 |
| slow | 3 | B | 1969 | 2769.1 | 503 | 52.8 | 154.1 |
| quick | 1 | A | 956 | 1599.1 | 443 | 154.8 | 139.4 |
| quick | 1 | B | 1210 | 1662.9 | 503 | 139.4 | 147.9 |
| quick | 2 | B | 950 | 1625.1 | 503 | 145.8 | 198.0 |
| quick | 2 | A | 1362 | 1612.0 | 443 | 200.2 | 153.8 |
| quick | 3 | A | 936 | 1560.5 | 443 | 152.2 | 166.4 |
| quick | 3 | B | 704 | 1499.6 | 503 | 165.9 | 96.2 |

- All 15 runs are valid. Slow: 5279 passed, 0 failed, 7 skipped. Quick: 5225 passed, 0 failed, 61 skipped.
  67 Swift Testing tests passed. They were planned samples, run one at a time.
- Load was 24 to 200 on 8 logical cores, from other jobs. Round 3 counts, although its load differed and
  step 1 also used 207 s more CPU.
- Slow medians: 1435 s (main), 1139 s (step 1). This is an indicated saving, not confirmed. Quick medians:
  956 and 950 s, per-round differences +254, -412, -232 s: no cost resolved.
- Slow-tier tests in flight (summed per-test elapsed s / step wall, 8 job slots): main 5.5, 6.1, 5.7; step 1
  7.8 in every round. The quick tier shows no difference (main 7.4 to 7.8, step 1 7.5 to 7.7). This measure
  was chosen after the data, supports the mechanism only, and can be inflated by contention.
- The gain applies only to a run whose timings file marks skipped tests that now run (such as slow after
  quick). With no marks the batch plan is the same as main's.
- Step 2 against step 1 on slow wall: -317, +288, -120 s. Dropped by its rule, no waiver: it adds a hand-kept
  group list for an unproven gain, while step 1 corrects a wrong input.
- Brief criterion "each kept step meets the keep rule": **not met, waived**. Unverified: the saving on an idle
  machine.

**Step 4** (11 worlds of 1024x512: seed 99 levels 1-8, and level 8 of seeds 1, 7, 1234). Sums over the worlds
of per-world medians (5 samples per world per run): median of 3 runs, with range. 1-minute load 99 to 152.

| Measure | CPU ms | Wall ms |
|---|---|---|
| Write (encode and write, no fsync) | 42.03 (38.90-42.16) | 87.48 (52.52-149.93) |
| Load (map, verify, build) | 132.56 (128.12-135.55) | 563.63 (380.04-622.44) |
| First load, fresh process | 149.39 (141.85-150.91) | 181.39 (169.82-184.63) |
| Generate | 4869.48 (4504.46-5035.18) | 34729.24 (22674.61-39775.07) |
| Load / generate | 0.0269 (0.0263-0.0294) | 0.0162 (0.0096-0.0275) |

- Size: 11,561,529 bytes in total, 1,050,765 to 1,051,226 bytes per world.
- Checks, the same in all 3 read runs: 0 differences in every field over 66 comparisons; re-encoding a loaded
  world gives the same bytes (11 of 11); the control comparison (level 1 against level 8) differs; the
  undamaged copy is accepted; all 287 one-bit flips, truncation, an appended byte, an empty file, a wrong
  version and bad values are rejected.
- Caveats: level 8 of seed 99 already has a boss arena (4 arena worlds, not 3). The final grid equals the
  pre-pass grid without its empty cells, so it is stored twice. A first load is not a cold-disk load. Wall
  figures vary with load.
- Sharing between processes: **undecided** until step 3 shows at least 30 s of repeated generation
  (load/generate CPU is under 0.25, so the answer is not "do not build").

**Where the time goes** (for `test-suite-profile-and-prune`; shares of summed per-test elapsed time under
load, pooled over the 9 slow runs, a ranking only, causes not profiled): the top 10 tests take about 31%, the
top 30 about 51%, the top 100 about 74%.
Largest: `BossArenaGenerationTests/testPlacementSucceedsOnThreeHundredSeeds` 6.0%,
`StreamedRunSaveResumeTests/testResumeMatchesUninterruptedRun` 3.9%,
`NestPlacementTests/testFullMatrixOneToFiveValidNests` 3.5%. The `BossArenaGenerationTests` class takes 11%.
The slow tier uses about 2600 s of CPU.

A test change in progress (`boss-arena-daily-seeds`, not merged) moves world tests to daily seeds, removes the
boss arena 300-seed and enclosed-seed tests and reduces other seed matrices. If it merges, the shares and
slow-tier times here no longer describe the suite, and step 1's saving is likely smaller (not measured).

No showcase scenario: nothing visible or behavioural changes.

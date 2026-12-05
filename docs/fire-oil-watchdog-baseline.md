# Fire-over-oil watchdog baseline

Local measurement report (dated log, not a blueprint). Measured
2026-12-05T10:53:37Z to 2026-12-05T11:48:51Z.

## Verdict

**NOT FOUND** under the noise rule, with a HIGH SPREAD note. The runs were
interleaved on a shared machine with uncontrolled ambient load. The ratio of
isolated medians (MAIN / BASE) is 0.7013, the ranges overlap, and the spreads
are BASE 31.07 % and MAIN 23.10 %.

- Culprit or bracket: n/a (the bisect only runs on a REAL verdict).
- Follow-up: `watchdog-load-robust-guard` (`Goals/Planning/`).
- Runs used: 16/40.

Every one of the 16 runs printed more than the 45 000 ms budget, at both
commits and in every arm (unloaded, loaded, parallel): BASE's unloaded median
is 208.0 % of the budget and MAIN's is 145.9 %. The loaded arm moved the
printed CPU time by -2 % to +8 % against the unloaded medians.

Cause not determined. Unmeasured hypotheses: toolchain/OS change since the
~24 s record, core placement (efficiency cores) or clock frequency under the
ambient load of other agents, other work on the machine, or absolute cost of
the scenario.

## Setup

- **BASE_SHA** `f70c3a9999409ecf89e530ec158dc5af31dd6bf4`, "headless-watchdog-perf:
  mark goal done in Goals/Merged/0.75.1.headless-watchdog-perf.md". Both
  `MARKETING_VERSION` lines in `Noirpx.xcodeproj/project.pbxproj` at BASE are
  `0.75.1` (lines 186 and 210). The script checks this in `init`.
- **MAIN_SHA** `7315cbea4889ed275032a14fbd48662200cb9e8d`. `main` resolved to it
  at 2026-12-05T10:36:34Z. The second session (below) carried it over with
  `MAIN_SHA_FIXED`, and it was recorded at 2026-12-05T10:40:57Z. `main` later
  moved to `41f90033`, which does not matter because the session pins
  MAIN_SHA.
- **HEAD** at init: `7315cbea4889ed275032a14fbd48662200cb9e8d`. At end: the same.
- **Test identity**: `git diff BASE MAIN -- Tests/SimulationCoreTests/HeadlessWatchdogTests.swift`
  is empty, and the blob is `0e35f8f0263724ebf34f59a5a746791329019a6d` at both.
- **Toolchain**: Apple Swift 6.4.2 (swiftlang-6.4.2.1.9, swift-driver 1.168.6),
  Xcode 27.2 (27B52), `/Applications/Xcode.app/Contents/Developer`. This
  toolchain built both BASE and MAIN.
- **Hardware**: Apple M3, arm64, `hw.ncpu` 8 (4 P-cores `hw.perflevel0`, 4
  E-cores `hw.perflevel1`), 16 GiB, macOS 27.2.1 (26B131). Power on every phase
  (init, probe, unloaded, loaded, parallel): AC power, battery 100 % charged,
  `lowpowermode 0`, no thermal, performance or CPU-power warning recorded.
- **Scratch dir**: `.build/measure-run2` (git-ignored). `NOIRPX_SLOW_TESTS`
  was unset at start, and the script unsets it.
- **Candidates**: N = 1097 first-parent commits after BASE (C[0] = BASE …
  C[1097] = MAIN). They form K + 1 = 112 segments S[0]..S[111] by
  (`Sources`, `Tests`, `Package.swift`) tree key.

Builds (release, tests included):

| commit | role | status | elapsed s | log |
|---|---|---|---|---|
| f70c3a99 | BASE | built | 222 | `logs/build-f70c3a99.log` |
| 7315cbea | MAIN | built | 345 | `logs/build-7315cbea.log` |

The first session (`.build/measure`) attempted the BASE build with
`swift build --build-tests -c release`. That build failed after 126 s on every
`@testable import` in the release test targets ("unable to resolve Swift module
dependency to a compatible module: 'GamePresentation'"). The failure comes from
the command, not from BASE: `swift build --build-tests -c release` does not
enable testability by default, so `@testable import` failed (log:
`.build/fire-oil-pass/build-f70c3a99-swiftbuild-fail.log`), while
`swift test -c release` (used by `checks.sh` and by the timed runs) built the
same BASE tree. The script now builds through `swift test` (see
Method), and the measurements ran in a fresh session dir with the same
MAIN_SHA. That first session ran no slow runs.

## Method

- **Metric**: the test's own `FireOverOil: <ms> ms` line, which is thread CPU
  time (`CLOCK_THREAD_CPUTIME_ID`) over ticks 2..10000 and is asserted below
  45 000 ms. Only this value enters medians, ratios, spreads, the line L and
  the verdict. XCTest seconds, wall seconds and load averages are context
  only.
- **Script**: `scripts/measure-fire-oil-watchdog.sh` (POSIX sh, BSD awk).
  Source trees come from `git archive` into `<dir>/src-<sha8>`, with scratch
  builds in `<dir>/build-<sha8>`. HEAD never moved.
- **Build** (`prepare`): `swift test -c release --package-path S --scratch-path B --filter 'MeasurePreflightNoSuchTest'`
  (log `build-<sha8>.log`), then the same command again as the preflight
  (log `preflight-<sha8>.log`). The preflight printed a single progress line and
  `Build complete!` in about 1-2 s at both commits (BASE `[1 / 4]`, 1,40 sec;
  MAIN `[1 / 3] GamePresentation`, 1,31 sec), so the timed runs start from a
  finished build.
- **Isolated run**: `swift test -c release --package-path S --scratch-path B --filter 'HeadlessWatchdogTests/testTenThousandTicksFireOverOilCompletes'`.
- **Probe** (MAIN, not a slow run):
  `swift test --parallel -c release --package-path S --scratch-path B --filter 'SaveCodecTests/testTickZeroRoundTripKeepsCommandsAndAdvancesIdentically'`,
  then the same command with `--verbose`. The probe looks for the test's
  unconditional `Control snapshot chunks:` print. Plain: absent. `--verbose`:
  present. So `PARALLEL_EXTRA=--verbose`.
- **Parallel run**: `swift test --parallel -c release --package-path S --scratch-path B --xunit-output <dir>/logs/<seq>-parallel-<role>-<sha8>.xml --verbose`.
- **Busy loops** (loaded arm): `yes > /dev/null &` × `hw.ncpu` (8), then a
  10 s settle. The loops are held across all four loaded runs, killed by
  recorded PID, and verified exited.
- **Interleave**: unloaded runs B M B M B M, then extension pairs (B, M).
  Loaded runs B M B M. Parallel runs B, then M.
- **Noise rule** (unloaded runs with status ok or assert-fail only):
  - median: sort ascending; odd n → middle value; even n → mean of the middle
    two.
  - spread = (max − min) / median; ratio = median_MAIN / median_BASE;
    disjoint = min_MAIN > max_BASE; high_spread = spread_BASE > 0.15 or
    spread_MAIN > 0.15.
  - Class, checked in this order (the first match wins): REAL iff ratio ≥ 1.20
    and disjoint; NOT_FOUND iff ratio < 1.10 or (not disjoint and ratio < 1.20);
    otherwise UNRESOLVED.
  - Extension pairs: up to 2 (B, M) pairs while the class is UNRESOLVED or the
    spread is high, re-evaluated after each pair.
  - Final verdict: fewer than 3 valid runs for either commit → INCONCLUSIVE;
    UNRESOLVED after extension → INCONCLUSIVE; otherwise the class. A high
    spread at decision time adds a "HIGH SPREAD" note and the verdict stands.
  - Comparisons are unrounded; values are printed to 4 decimals. Line
    L = sqrt(median_BASE × median_MAIN).
- **Segment reduction** (bisect domain): adjacent first-parent commits with the
  same `git rev-parse <sha>:Sources <sha>:Tests <sha>:Package.swift` key form a
  segment. Only each segment's first commit would be measured.
- **Status values**: ok; assert-fail (rc ≠ 0 with a printed value ≥ 45 000,
  valid); error (rc ≠ 0 with a printed value < 45 000, excluded); suite-fail
  (parallel, rc ≠ 0, value parsed, valid); parse-error; interrupted. A
  `rebuilt` flag records whether any object file in the scratch build dir was
  written during the run. It was `no` in all 16 runs.
- **Fixture verification before any real run** (no swift). The script's
  `verdict` was run on hand-written `results.tsv` fixtures, and each result
  matched the rule:

  | fixture | result |
  |---|---|
  | ratio 1.2000, disjoint | REAL |
  | ratio 1.1900, disjoint | UNRESOLVED → INCONCLUSIVE |
  | ratio 1.0900 | NOT_FOUND |
  | ratio 1.2000, overlapping ranges | UNRESOLVED → INCONCLUSIVE |
  | ratio 1.1500, overlapping ranges | NOT_FOUND |
  | error, parse-error and interrupted rows present | rows ignored; REAL from the 3 + 3 valid rows |
  | BASE spread 0.40 | REAL with HIGH SPREAD |
  | MAIN with 2 valid runs | INCONCLUSIVE (insufficient valid runs) |
  | n = 4 | median is the mean of the middle two |

  The printed-value parser:
  - It returned `24012.345` for `FireOverOil: 24012.345 ms (avg 2.4012345 ms/tick)`
    and for two identical copies of that line.
  - It returned NA for two differing values and for no line.
  - It returned `4.5e+04` for the exponent form.

  The XCTest-seconds regex returned `24.137` from a real-format line. `plan`
  reported 112 segments (K = 111). An independent read-only check agrees:
  `git rev-list --first-parent --count f70c3a99..7315cbea -- Sources Tests Package.swift`
  (full SHAs) prints 111, so K + 1 = 112 segments (N = 1097 from the same
  command without the path limit). Git lists a commit under a path limit
  exactly when its `Sources`, `Tests` or `Package.swift` tree differs from its
  first parent's, which is the adjacent key change the script counts. The
  per-commit `git rev-parse <sha>:Sources <sha>:Tests <sha>:Package.swift` loop
  could not be run in the implementer's shell, so this check uses the
  equivalent path-limited count (raw output in
  `.build/fire-oil-pass/segment-check.txt`, git-ignored). Two commits in
  segment 1 (`714855f4`, `e756b522`) share `Sources` tree `9ba1fc28…`.
- **Deviation**: the brief made the script optional, and the approved spec
  required it, so it exists as a reusable, resumable procedure.

## Per-run table

| seq | phase | role | commit | idx | UTC start | load before | load after | printed ms | XCTest s | wall s | rc | status | rebuilt | tests total/failed |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | unloaded | BASE | f70c3a99 | 0 | 2026-12-05T10:53:37Z | 2.80 4.56 4.61 | 3.19 4.13 4.43 | 95784.912375 | 99.046 | 107 | 1 | assert-fail | no | - |
| 2 | unloaded | MAIN | 7315cbea | 1097 | 2026-12-05T10:55:24Z | 3.18 4.11 4.42 | 3.71 4.05 4.37 | 71987.737208 | 73.641 | 81 | 1 | assert-fail | no | - |
| 3 | unloaded | BASE | f70c3a99 | 0 | 2026-12-05T10:56:45Z | 3.71 4.05 4.37 | 2.92 3.65 4.17 | 99949.234292 | 102.430 | 108 | 1 | assert-fail | no | - |
| 4 | unloaded | MAIN | 7315cbea | 1097 | 2026-12-05T10:58:33Z | 2.92 3.65 4.17 | 7.38 5.00 4.64 | 60317.089875 | 73.861 | 82 | 1 | assert-fail | no | - |
| 5 | unloaded | BASE | f70c3a99 | 0 | 2026-12-05T10:59:55Z | 7.38 5.00 4.64 | 4.00 4.50 4.48 | 91425.285583 | 96.798 | 103 | 1 | assert-fail | no | - |
| 6 | unloaded | MAIN | 7315cbea | 1097 | 2026-12-05T11:01:38Z | 4.00 4.50 4.48 | 3.58 4.23 4.38 | 65652.160792 | 71.955 | 80 | 1 | assert-fail | no | - |
| 7 | unloaded | BASE | f70c3a99 | 0 | 2026-12-05T11:02:58Z | 3.58 4.23 4.38 | 4.91 4.59 4.50 | 93620.675542 | 99.187 | 105 | 1 | assert-fail | no | - |
| 8 | unloaded | MAIN | 7315cbea | 1097 | 2026-12-05T11:04:44Z | 4.91 4.59 4.50 | 4.16 4.40 4.43 | 56824.884666 | 61.975 | 67 | 1 | assert-fail | no | - |
| 9 | unloaded | BASE | f70c3a99 | 0 | 2026-12-05T11:05:51Z | 4.16 4.40 4.43 | 4.70 4.55 4.49 | 70858.947167 | 78.249 | 82 | 1 | assert-fail | no | - |
| 10 | unloaded | MAIN | 7315cbea | 1097 | 2026-12-05T11:07:13Z | 4.70 4.55 4.49 | 4.55 4.57 4.51 | 67633.430959 | 72.696 | 80 | 1 | assert-fail | no | - |
| 11 | loaded | BASE | f70c3a99 | 0 | 2026-12-05T11:09:03Z | 5.24 4.70 4.55 | 11.77 10.38 7.49 | 101619.814875 | 324.042 | 340 | 1 | assert-fail | no | - |
| 12 | loaded | MAIN | 7315cbea | 1097 | 2026-12-05T11:14:43Z | 11.77 10.38 7.49 | 13.20 11.46 8.58 | 60575.565625 | 200.449 | 221 | 1 | assert-fail | no | - |
| 13 | loaded | BASE | f70c3a99 | 0 | 2026-12-05T11:18:24Z | 13.20 11.46 8.58 | 11.61 12.24 10.13 | 100463.752875 | 397.878 | 416 | 1 | assert-fail | no | - |
| 14 | loaded | MAIN | 7315cbea | 1097 | 2026-12-05T11:25:20Z | 11.61 12.24 10.13 | 12.02 12.12 10.56 | 67721.814708 | 209.935 | 230 | 1 | assert-fail | no | - |
| 15 | parallel | BASE | f70c3a99 | 0 | 2026-12-05T11:29:22Z | 10.84 11.87 10.49 | 7.21 10.54 10.37 | 97171.591917 | 156.130076583 | 282 | 1 | suite-fail | no | 871/3 |
| 16 | parallel | MAIN | 7315cbea | 1097 | 2026-12-05T11:34:04Z | 7.21 10.54 10.37 | 15.27 25.72 23.30 | 53632.472792 | 625.292029583 | 887 | 1 | suite-fail | no | 1434/1 |

Load columns are `vm.loadavg` (1, 5, 15 min). For the parallel rows, XCTest s
is the xUnit `time=` of the fire-over-oil test case.

## Isolated arm (ambient load)

Ambient load during the unloaded runs was about 3-7 (1-minute average). Other
work was running on this shared Mac, and the script did not control it.

| evaluation | BASE median | MAIN median | BASE spread | MAIN spread | ratio | ranges | class | high spread |
|---|---|---|---|---|---|---|---|---|
| after 3 pairs | 95784.9124 | 65652.1608 | 0.0890 | 0.1778 | 0.6854 | overlap | NOT_FOUND | yes |
| after 4 pairs (extension 1) | 94702.7940 | 62984.6253 | 0.0900 | 0.2407 | 0.6651 | overlap | NOT_FOUND | yes |
| after 5 pairs (extension 2, final) | 93620.6755 | 65652.1608 | 0.3107 | 0.2310 | 0.7013 | overlap | NOT_FOUND | yes |

- Final values (`verdict.txt`):
  - BASE: n = 5, median 93620.6755, min 70858.9472, max 99949.2343.
  - MAIN: n = 5, median 65652.1608, min 56824.8847, max 71987.7372.
  - Ranges overlap (MAIN's min 56824.8847 < BASE's max 99949.2343).
  - Line L = 78398.9773. Extension pairs used: 2 (both were triggered by high
    spread).
- Unloaded median as a share of the 45 000 ms budget: BASE 208.0 %, MAIN
  145.9 %. For context, 2026-12-04 recorded 41.6 s isolated (at load about 10)
  and 51.3 s in the parallel suite, and the 0.75.1 delivery notes record about
  24 s. Today's MAIN median (65.7 s, at load about 4) and BASE median (93.6 s)
  are well above both. This report does not explain the gap to those earlier
  numbers (see the last section).

## Controlled-load arm

- NCPU: 8 busy loops (`yes`), PIDs 39595-39602. They started at
  2026-12-05T11:08:53Z, and the script verified them exited at
  2026-12-05T11:29:11Z (`loaded.history`). An external
  `ps -p 39595,…,39602 -o pid=,comm=` after the phase listed no processes
  (rc 1).
- Load (1-minute average) was 5.24 when the first loaded run started, 10 s
  after the loops started. It was 11.6-13.2 at every later run boundary.

| commit | loaded runs (ms) | loaded median | unloaded median | loaded / unloaded |
|---|---|---|---|---|
| BASE f70c3a99 | 101619.8149, 100463.7529 | 101041.7839 | 93620.6755 | 1.0793 |
| MAIN 7315cbea | 60575.5656, 67721.8147 | 64148.6902 | 65652.1608 | 0.9771 |

Saturating all 8 cores raised XCTest/wall time by about 3.2-4.0× at BASE
(324-398 s against the unloaded medians 99.0 s XCTest and 105 s wall) and by
about 2.8-2.9× at MAIN (200-210 s against 72.7 s XCTest and 80 s wall). The
printed thread CPU time moved by only -2 % to +8 %, which is inside the
unloaded spread.

Hypotheses, not measured: the thread-CPU-time metric shields the assertion
from CPU contention, and the budget failure is the absolute cost of the
scenario. This arm cannot exclude core-type or frequency inflation: if the
test thread was already running off the P-cores during the ambient-load
"unloaded" arm, the loaded arm would show little further change, and it does
not record core placement or frequency.

## Parallel-suite arm

- **Probe**: passing-test prints are hidden under plain `--parallel` and
  visible with `--verbose`. Both parallel runs therefore used `--verbose`.

  | commit | printed ms | parallel / unloaded median | tests total / failed | failing tests | load before → after | wall s |
  |---|---|---|---|---|---|---|
  | BASE f70c3a99 | 97171.5919 | 1.0379 | 871 / 3 | fire-over-oil, idle-cave watchdog, `IdleCaveBenchTests.testIdleCavePerformance` | 10.84 → 7.21 | 282 |
  | MAIN 7315cbea | 53632.4728 | 0.8169 | 1434 / 1 | fire-over-oil | 7.21 → 15.27 | 887 |

- The two suites differ in size (871 vs 1434 test cases), so the arm compares
  different amounts of concurrent work. It is one run per commit and decides
  nothing.
- Under `--parallel`, output visibility can depend on pass or fail. A failing
  test's output may show where a passing one's would not. Here `--verbose` made
  the print visible regardless, and visible-versus-hidden is not a finding.

## Bisect

Not run: the verdict is NOT FOUND, and the script's `bisect` exits 6 ("bisect
runs only when the verdict is REAL").

## Culprit confirmation

Not applicable (no bisect).

## Run budget

16/40 slow runs: 10 unloaded (6 + 2 extension pairs), 4 loaded, 2 parallel,
0 bisect, 0 confirm. No run was interrupted or excluded. The probe and the
build/preflight invocations are not slow runs.

## What this does and does not prove

- It shows that on one shared local Apple-silicon Mac (M3, 4P + 4E) with this
  toolchain, no slowdown of MAIN against 0.75.1 was found under the noise rule
  (interleaved runs, uncontrolled ambient load, ratio 0.70, ranges overlap,
  HIGH SPREAD). MAIN's printed CPU time is lower in every arm, but the load
  was not equal or controlled, so this is not a speed-up claim.
- Ambient load was not controlled. Other work was running, and the 1-minute
  load average was about 3-7 during the isolated arm. BASE's 31 % spread comes
  from one run (seq 9, 70.9 s) against four runs at 91-100 s. That variation
  is consistent with the thread running on different core types or at
  different frequencies, which this test does not record.
- BASE was built with today's toolchain (Swift 6.4.2, Xcode 27.2), not the
  toolchain that produced the 0.75.1 numbers. The about 24 s recorded at 0.75.1
  and the 41.6 s / 51.3 s from 2026-12-04 cannot be reproduced or explained
  from these runs. Possible causes include toolchain, OS, hardware class, or
  core placement, and none of them were measured.
- This is not iPhone or CI evidence.
- Thread CPU time grows when the thread runs on an E-core or at a lower
  frequency. The loaded arm sizes that effect only for this Mac. `yes` ×
  `hw.ncpu` loads the E-cores too.
- The parallel arm compares suites of different sizes (871 vs 1434 tests).
- Swift writes its usual user-level caches outside the scratch dir. The script
  itself writes only under its MEASURE_DIR.

## Reproduce

```sh
sh scripts/measure-fire-oil-watchdog.sh help
sh scripts/measure-fire-oil-watchdog.sh plan
sh scripts/measure-fire-oil-watchdog.sh init
sh scripts/measure-fire-oil-watchdog.sh prepare base
sh scripts/measure-fire-oil-watchdog.sh prepare main
sh scripts/measure-fire-oil-watchdog.sh probe
sh scripts/measure-fire-oil-watchdog.sh unloaded
sh scripts/measure-fire-oil-watchdog.sh loaded
sh scripts/measure-fire-oil-watchdog.sh parallel
sh scripts/measure-fire-oil-watchdog.sh verdict
sh scripts/measure-fire-oil-watchdog.sh table
# only when the verdict is REAL:
sh scripts/measure-fire-oil-watchdog.sh bisect
sh scripts/measure-fire-oil-watchdog.sh confirm
```

This session used `MEASURE_DIR=$PWD/.build/measure-run2` with
`MAIN_SHA_FIXED=7315cbea4889ed275032a14fbd48662200cb9e8d`. Set
`MAIN_SHA_FIXED` to reproduce against the same MAIN.

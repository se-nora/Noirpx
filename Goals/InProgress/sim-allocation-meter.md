---
id: sim-allocation-meter
title: Allocation meter for the simulation tick in SimBenchmark
status: inprogress
priority: 41
complexity: 4
runner: claude
track: perf
depends: []
blocked-by: []
areas: [sim-engine, tests-infra]
---

## Why
The allocation goals (`sim-scratch-buffers`, `sim-thermal-transfers-inline`, `sim-destinations-in-scratch`, `sim-explosion-queue-ring`) each claim to remove heap allocations from `Simulation.advance`, and nothing in the repository counts them: no test and no `SimBenchmark` mode reports allocations. Their old acceptance bar ("P95 <= 3.5 us") does not match measured ticks, which run from hundreds to thousands of microseconds. A meter that prints allocations per tick gives those goals an observable acceptance and gives PLAN.md a baseline.

## Scope
- A `SimBenchmark` mode (a new flag next to `--digest`, `--phased`, `--streaming`) that advances each benchmark scene for a fixed number of ticks after a warm-up and prints, per scene and per schedule (scan, phased with 1 and 4 workers), the heap allocations per tick (mean and max).
- The counting mechanism lives in the benchmark executable or a test support target, never in `SimulationCore`: the core stays free of platform and measurement code. The delivery pass picks the mechanism available on macOS without a new dependency and records the choice and its blind spots in the Result.
- Scenes: the three `--phased` scenes (`PhasedBenchmark.swift:70-72`) plus the cave scenes the benchmark already knows.
- The output is machine-readable enough to diff two runs (one line per scene and schedule).
- The baseline table on current `main` is recorded in PLAN.md next to the tick-time tables.

Non-goals: removing any allocation, a zero-allocation gate in `scripts/checks.sh` (it becomes possible only once the allocation goals land), Instruments runs, iPhone measurement.

## Acceptance
- [ ] The new `SimBenchmark` mode prints one line per scene and schedule with allocations per tick, and two consecutive runs print identical counts (the meter is deterministic, or the Result states the measured spread and why).
- [ ] A test proves the meter counts: a closure that makes a known number of array allocations is reported with that number, and an empty closure with zero.
- [ ] `grep -rn` shows no measurement code under `Sources/SimulationCore`.
- [ ] The baseline table is in PLAN.md and the README or build notes name the command.
- [ ] `SimBenchmark --digest` output is unchanged.
- [ ] No showcase scenario: tooling.

## Result

`SimBenchmark --allocations` (exclusive of every other flag) counts heap
allocations per simulation tick for the nine regular scenes, each under scan
and phased on 1 and 4 workers, and prints 27 lines: 24
`SCENE=… MODE=scan|phased WORKERS=0|1|4 UNCOUNTED_TICKS=… TICKS=540
ALLOCS_PER_TICK_MEAN=… ALLOCS_PER_TICK_MAX=… DIGEST=…` lines and 3
`SCENE=cave_run_1024x512 MODE=… WORKERS=… UNAVAILABLE=not_playing AT_TICK=261`
lines. Code: `Sources/SimBenchmark/AllocationMeter.swift` (meter),
`AllocationBenchmark.swift` (runs, exempt set, phased agreement),
`CommandLineMode.swift` and `main.swift` (flag); `Scene.swift` only gained a
`schedule` parameter for the cave scenes. The baseline is in PLAN.md
("Allocation baseline"), the command and both line formats in README.

Mechanism: the meter installs a C-convention hook in libmalloc's
`malloc_logger` slot (looked up with `dlsym`; `libsystem_malloc.tbd` exports
`_malloc_logger`, no public header) and counts an event iff its type has the
allocate bit (malloc, calloc, realloc once; frees and VM events not) on every
thread, into atomics, only while `advanceTick` runs. Viewport creation,
snapshot publish and rasterization run outside the count; the warm-up and the
first 60 scripted ticks run uncounted, then 540 ticks are counted. A fixed
calibration workload (6 allocations) is checked when the meter installs and
after the last run; a mismatch, a missing symbol or an occupied slot exits 1.
No measurement code is in `SimulationCore`.

Blind spots: allocations that bypass the hooked allocator (direct `mmap`,
`vm_allocate`) are not counted, and reuse inside allocator-side caches
(libdispatch continuations, autorelease pages) is invisible; copy-on-write
against a retained snapshot is counted inside the tick that writes; the cave
ticks include the `CaveRun` game logic (character, input script), not only the
material simulation; allocations by unrelated runtime threads during a tick
are counted; one-time lazy initialization that first runs inside a counted
tick is counted there and inflates MAX; `-Onone` code inside a counted tick
can add allocations of its own; `malloc_logger` has no stable contract, which
the calibration guards against but cannot rule out for future libmalloc
versions.

Spread (narrows acceptance line 1): two consecutive Release runs on 90013ae0
printed byte-identical scan, phased-1 and unavailable lines (19 of 27 lines).
The 8 measured phased-4 lines differ between runs, digests always equal: mean
ranges sand_avalanche 70033.64 to 70036.13, water_oil_pool 1723743.99 to
1723744.20, fire_oil_burn 1705903.37 to 1705903.41, idle_cave 2111.04 to
2111.64, cave_run 2025.53 to 2026.05, idle_cave_512x256 7997.27 to 7998.79,
cave_run_512x256 8058.94 to 8059.24, idle_cave_1024x512 17466.14 to
17466.16; max values at most 2 apart. The largest mean spread is 2.49 per
tick, under max(1%, 1/tick). On 90013ae0, phased-4 counts 34 to 42 more per tick than
phased-1 (about 32 to 42 across all five runs) in every scene and only that excess moves, so the probable cause is
worker dispatch on four threads (scheduling-dependent allocations in the
dispatch path), not the simulation; not diagnosed further. The meter is
therefore deterministic for scan and phased-1 and states the phased-4 spread.
The PLAN.md rows are the first run's. Wall time per run 1,015 and 1,307 s with
other work on the machine (1-minute load average 8 to 28 at start and end).
The scan and phased-1 lines, cave scenes included, are byte-identical to the
runs on 8501a59f, before `main`'s levitation change. Three runs on 8501a59f
had also printed identical scan, phased-1 and unavailable lines among
themselves (largest phased-4 mean spread 4.82 per tick).

Unavailable lines: cave_run_1024x512 leaves `.playing` at tick 261 under scan,
phased 1 and phased 4 on the claim commit 8501a59f before any change here
(`--digest` already exits 1 there with `Error: cave_run_1024x512: outcome is
not .playing at tick 261`), and still does at the same tick on 90013ae0; the
cause is not diagnosed in this goal. The one
exempt scene is the constant `allocationNotPlayingExemptScenes`; only its
`sceneNotPlaying` becomes the unavailable line, any other scene or error exits
1. Removing the exemption belongs to planning goal
`bench-cave-run-1024-outcome`; the text it needs is in planning goal
`allocation-goals-meter-acceptance`. Acceptance line 1 is therefore met with 24 measured
and 3 unavailable lines, not 27 measured ones.

Debug finding: at `-Onone` each `for`-in iteration made one counted heap
allocation (the simulation core stays optimized in Debug; SimBenchmark and
the tests do not), which broke the exact calibration in Debug. Counted code in
the meter and its tests uses `while` loops with an Int index; README says to
use a Release build and that Debug counts are not comparable.

Verification (Release unless stated):
- `python3 scripts/run-unit-tests.py --filter AllocationMeterTests --scratch-path .build`: 10 passed; same with `-c debug`: 10 passed; 20 direct Release `xcrun xctest -XCTest SimulationCoreTests.AllocationMeterTests` runs plus 1 Debug run: 0 failures each, other-thread excess over 1000 = 0 in all.
- Focused `AllocationMeterTests|SimBenchmarkAllocationRunTests|SimBenchmarkCommandLineModeTests|StreamingPriorityBenchmarkTests`: 44 passed on 90013ae0. After two more tests were added, the three suites other than `StreamingPriorityBenchmarkTests` passed 40 in Release and 40 with `-c debug`.
- `scripts/checks.sh <worktree> --quick`: exit 0 (warning gate PASS, XCTest 2328 passed and 37 skipped, Swift Testing 31 passed, replay golden digests matched). It builds no app; the delivery checks do.
- `--allocations` x2 on 90013ae0 (`swift run -c release --skip-build`): exit 0, 27 lines (24 `TICKS=540`, 3 `AT_TICK=261`), empty stderr. All 8 scan digests equal `--digest`, the dense phased digests equal `--phased`, phased-1 equals phased-4 for every scene. `--allocations --digest`: exit 1, usage, empty stdout.
- `--digest` with and without the branch changes on 8501a59f: the 8 `DIGEST=` lines are byte-identical, both exit 1 with `Error: cave_run_1024x512: outcome is not .playing at tick 261`; `--phased`: all 12 digests identical, exit 0.
- On 90013ae0 `--digest` prints the same 8 `DIGEST=` lines and the same error (exit 1), and `--phased` the same 12 digests (exit 0).
- `git diff main...HEAD` and the working tree leave `Sources/SimulationCore`, `Sources/GamePresentation` and `Package.swift` unchanged; `grep -rnE 'malloc_logger|malloc_zone|AllocationMeter' Sources/SimulationCore` finds nothing.
- `python3 scripts/warning-gate.py --logs .goal/build-release-r2.log` (incremental Release build of the `SimBenchmark` product): PASS, no new warning; the same on `.goal/merged-build.txt` (90013ae0).
- Exit statuses and stderr of the two 90013ae0 `--allocations` runs, and the exit status of `--allocations --digest`, were observed when the commands ran but not saved to files. The 8501a59f runs' exit 0 and empty stderr are saved.

Verdicts: code review APPROVE, tester PASS, QA PASS (accept with limits), product owner ACCEPT. No showcase scenario (tooling goal).

Unverified: iPhone behaviour and counts (not claimed); macOS and iOS app builds before delivery; end-to-end CLI exit 1 for a foreign logger, a calibration mismatch or a phased disagreement (unit-tested only in parts); the cause of the extra phased-4 allocations and their variation; `malloc_logger` has no stable contract.

Follow-up: planning goal `allocation-goals-meter-acceptance` (rewrite the acceptance of `sim-thermal-transfers-inline`, `sim-destinations-in-scratch` and `sim-allocation-free-tick`, whose "P95 <= 3.5 us" bar cannot be met, and complete `bench-cave-run-1024-outcome`).

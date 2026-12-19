# Watchdog CPU time: fire over oil and idle cave

## Summary

**Current bound: instructions retired, not CPU time.** Both 10 000-tick tests in
`Tests/SimulationCoreTests/HeadlessWatchdogTests.swift` assert that the
instructions retired by their timed ticks (`ri_instructions` from
`proc_pid_rusage`, process-wide) are at most twice a release basis:

| scene | basis | bound |
|---|---|---|
| fire over oil | 264 151 785 420 | 528 303 570 840 |
| idle cave | 53 452 284 938 | 106 904 569 876 |

The bases are release counts (`swift test -c release`) with Apple Swift 6.4.2
(swiftlang-6.4.2.1.9) for arm64-apple-macosx27.2, on Apple silicon with 4
performance and 4 efficiency CPUs. They are measured on the source tree of goal
`watchdog-cpu-bound-change`, not on `6fdbe3c2`, which the CPU-time tables below
describe. The bases are lower than the `6fdbe3c2` probe counts in this document
(default priority: fire 264.2e9 against 321.3e9, idle 53.5e9 against 56.5e9),
and this document does not explain the gap. The test file holds each basis next
to its constant. Thread CPU time, the ratio of process to thread CPU time and
the max tick are printed, not asserted, and a debug build does not assert the
instruction count. The reason: thread CPU time follows core placement, while
instruction counts, as measured by the probe on `6fdbe3c2`, agree within
0.24 % across conditions.

**Cause of the spread between conditions: core placement and the clock rate of
the core the timed thread runs on.** In every condition each scene does the same
work (equal digests and work counters, instruction counts within 0.24 %). Thread
CPU time rises as the share of CPU time on performance cores falls, because an
efficiency core needs more cycles for the same instructions and, under the
background class, runs at a much lower clock.

| scene | default priority | default, full suite in parallel | background priority |
|---|---|---|---|
| fire over oil, CPU ms (P-core share) | 20 392 (99 %) | 26 093 (60 %) | **52 954** (0 %) |
| idle cave, CPU ms (P-core share) | 3 417 (99.7 %) | 4 993 (52 %) | 10 113 (0 %) |

A 45 000 ms thread-CPU bound fails for fire over oil at background priority
(52 954 ms) and holds in the other five measurements. Each cell is one run
(n = 1), and every run has `alone=no` (see Limits).

## Definitions

- **CPU ms**: thread CPU time (`CLOCK_THREAD_CPUTIME_ID`) of the timed ticks,
  record field `thread_cpu_ms`.
- **P-core share** (`p_share`): CPU time on performance cores divided by process
  CPU time, from `proc_pid_rusage`. `p_ghz` and `e_ghz` are cycles divided by
  CPU time per core type.
- **Instructions retired**: `ri_instructions` from `proc_pid_rusage`
  (`RUSAGE_INFO_V6`), the instructions completed by all threads of the process.
  A figure for a scene is the difference over its timed ticks.
- **Active chunk**: an allocated or overflow chunk in the scene's region that has
  an acting cell or a dirty rect, which is the source rule of the material pass.
- **Acting cell**: a cell whose material `acts` (`MaterialBehavior.acts(for:)`):
  it draws on the random stream every tick and keeps its chunk awake.
- **Acting oil cell**: an oil cell, given that oil acts (`oil_acts=true`).
- **Priority label** (`priority_label`): `background` if the process or thread
  carries `darwinbg` or the base priority (`pth_priority`) is 4 or less,
  otherwise `default`. The scheduled priority (`pth_curpri`) decays under load
  and does not decide the label.
- **alone**: `yes` only if no test or build process outside the run's own runner
  is seen at the start, at the checkpoints and at the end.

## Setup and probe copy

The measured source is the tree of `main` commit `6fdbe3c2`; the commits on top
of it in the measuring checkout change no file under `Sources/` or `Tests/`
(`env.txt` records `src_sha=8ff794186c19596f8a1dce21b39f01b30eccf29b`). The
probe is `scripts/measure-fire-oil-watchdog.sh` with
`probe_sha=8d22c9cce61bfe108fffeda7fc36452a197a047441c10fdddf9ff420a3006c86`.

Machine and toolchain, as recorded per run: Apple silicon with 4 performance and
4 efficiency CPUs, Apple Swift 6.4.2 (swiftlang-6.4.2.1.9), macOS target 27.2,
AC power, no thermal, performance or CPU power warning. Release configuration.

The probe runs in a `git archive` copy under `.goal/watchdog/src`. The copy
differs from the tree in these ways (`.goal/watchdog/copy-diff.patch`):

- `Tests/SimulationCoreTests/WatchdogProbeTests.swift` is added, with
  `testFireOverOilProbe` and `testIdleCaveProbe`. They build the scenes of the
  two 10 000-tick watchdog tests (fire: seed 1003 and the same commands and
  active region; idle: `CaveRun(seed: 1, width: 256, height: 128)` with no
  input). They assert no time bound.
- `Sources/SimulationCore/Session/Simulation.swift` gets an appended extension,
  `watchdogProbeActiveChunkCount(in:)`, which counts active chunks. It is called
  only outside the timed region.
- In `Tests/SimulationCoreTests/HeadlessWatchdogTests.swift` the two
  `testTenThousandTicks...` methods are renamed `disabledTenThousandTicks...`,
  so that the parallel run does not run each scene twice.
- The copy has no `.git` directory.

Probe reads are outside the timed region. The fire probe sums thread CPU time
per tick around `advance` alone, and pauses its process counters at ticks 50,
100 and every 1000. The idle probe's thread CPU time covers its loop around
`advance`, paused every 1000 iterations. While paused, a probe lists other
processes and, at checkpoints, reads the snapshot, digest and counts. The
snapshot reads fill the simulation's snapshot cache; the idle scene gets one
such read at tick 1000 that the original test does not make. The cost of that
cache difference is not measured. The process counters (CPU time, instructions,
cycles) of the fire probe also cover its loop around `advance`;
`proc_over_thread` is 1.0000 to 1.0001 in all runs, so the timed thread is the
only busy one and the counters describe it.

## Runs

Records are in `.goal/watchdog/runs/<condition>/` of the measuring checkout.
Every run exits 0. Single-scene conditions run one probe test; `parallel` runs
the whole suite with `NOIRPX_SLOW_TESTS=1` and `NOIRPX_BENCHMARK=1` (2401 XCTest
tests pass, 1 is skipped, 31 Swift Testing tests pass), with both probes started
first.

| condition | scene | label | darwinbg (process) | base / scheduled priority, start to end | load average start | load average end |
|---|---|---|---|---|---|---|
| fire-default | fire | default | 0 | 31/31 to 31/31 | 3.84 4.90 6.38 | 3.92 4.85 6.33 |
| idle-default | idle | default | 0 | 31/31 to 31/31 | 4.96 6.52 7.19 | 4.81 6.47 7.16 |
| parallel | fire | default | 0 | 31/31 to 31/27 | 5.01 6.33 7.08 | 15.75 9.28 8.14 |
| parallel | idle | default | 0 | 31/31 to 31/31 | 5.01 6.33 7.08 | 8.40 7.01 7.32 |
| fire-background | fire | background | 1 | 4/4 to 4/4 | 13.46 10.91 9.21 | 8.37 10.04 9.02 |
| idle-background | idle | background | 1 | 4/4 to 4/4 | 3.81 8.84 9.43 | 4.56 8.77 9.40 |

| condition | scene | thread CPU ms | process CPU ms | P share | P GHz | E GHz | instructions | cycles | wall ms |
|---|---|---|---|---|---|---|---|---|---|
| fire-default | fire | 20391.9 | 20393.7 | 0.9900 | 3.10 | 2.74 | 321270966883 | 63075119411 | 20458.9 |
| idle-default | idle | 3416.7 | 3416.8 | 0.9968 | 3.61 | 2.74 | 56541232539 | 12318199984 | 3419.8 |
| parallel | fire | 26092.6 | 26095.7 | 0.6008 | 2.68 | 2.73 | 321539867085 | 70461234142 | 59516.0 |
| parallel | idle | 4992.7 | 4992.8 | 0.5217 | 2.95 | 2.75 | 56617166467 | 14235778403 | 11400.9 |
| fire-background | fire | 52953.8 | 52960.8 | 0.0000 | NA | 1.65 | 321897308999 | 87128013441 | 66994.7 |
| idle-background | idle | 10113.4 | 10113.5 | 0.0000 | (1) | 1.66 | 56676407157 | 16836286875 | 12168.4 |

(1) The record holds 3.47, computed from 46 158 cycles in 0.013 ms of
performance-core time, which is too little to be a clock reading.

## Equal work

The checkpoints are after 1000 and 10 000 ticks of each scene. The idle run
starts at simulation tick 1, so its records read ticks 1001 and 10001.

| condition | scene | ticks completed | digest at 1000 | active chunks | acting oil cells | digest at 10 000 | active chunks | acting oil cells |
|---|---|---|---|---|---|---|---|---|
| fire-default | fire | 10000 | 72795a5a3036e369 | 8 | 1600 | 5e08663308a76699 | 8 | 1600 |
| parallel | fire | 10000 | 72795a5a3036e369 | 8 | 1600 | 5e08663308a76699 | 8 | 1600 |
| fire-background | fire | 10000 | 72795a5a3036e369 | 8 | 1600 | 5e08663308a76699 | 8 | 1600 |
| idle-default | idle | 10000 | abc7a7abc8df2175 | 8 | 9 | 92899644f9b33224 | 8 | 9 |
| parallel | idle | 10000 | abc7a7abc8df2175 | 8 | 9 | 92899644f9b33224 | 8 | 9 |
| idle-background | idle | 10000 | abc7a7abc8df2175 | 8 | 9 | 92899644f9b33224 | 8 | 9 |

The fire scene holds 1600 oil cells, all acting, and its acting-cell count is
1600 at both checkpoints. Its own count checks pass in all three runs
(`check_failed=none`). The idle scene has 305 acting cells at both checkpoints,
9 of them oil. The idle run does all 10 000 ticks (`outcome=playing`,
`level_complete=false`), so its per-10 000 average is over real ticks.

## Cause

The work is equal, so a CPU time difference is not a simulation difference. CPU
time is cycles divided by clock rate, and both factors move with placement.
Relative to the default-priority run of the same scene:

| condition | scene | CPU time | cycles | clock (cycles / process CPU time) |
|---|---|---|---|---|
| parallel | fire | 1.28 x | 1.12 x more | 1.15 x slower (2.70 GHz against 3.09) |
| fire-background | fire | 2.60 x | 1.38 x more | 1.88 x slower (1.65 GHz against 3.09) |
| parallel | idle | 1.46 x | 1.16 x more | 1.26 x slower (2.85 GHz against 3.61) |
| idle-background | idle | 2.96 x | 1.37 x more | 2.17 x slower (1.66 GHz against 3.61) |

The extra cycles follow the core type. Instructions per cycle, from the
per-core-type counters:

| scene | performance cores | efficiency cores |
|---|---|---|
| fire | 5.11 (default), 5.10 (parallel) | 3.77 (parallel), 3.69 (background) |
| idle | 4.59 (default, whole process), 4.52 (parallel) | 3.34 (parallel), 3.37 (background) |

The clock of one core type also varies: efficiency cores run at 2.73 to 2.75 GHz
in the default and parallel runs and at 1.65 to 1.66 GHz in the background runs,
and performance cores range from 2.68 to 3.61 GHz. Thread CPU time therefore
depends on scheduling class and on what else the machine does. Instructions
retired do not: they agree within 0.2 % across conditions for fire over oil and
within 0.24 % for the idle cave.

This statement covers the spread between the conditions measured here. It does
not explain figures recorded without placement data (see Earlier figures).

## Fire-over-oil steady-state cost

From `sh scripts/measure-fire-oil-watchdog.sh profile`
(`.goal/watchdog/profile/sample.txt`): `sample` at 1 ms for 5 s on a separate
5000-tick run of the fire scene, started about 1 s after the timed region
begins. It is a profile, not a timing measurement.

The dominant cost is the material pass of `Simulation.advance` (measured against
the removed scan pass) evaluating the oil cells. Of 3361 main-thread samples under the probe:

| called from `advance` | samples | share |
|---|---|---|
| `MaterialBehavior.secondaryDestinations` | 1193 | 35 % |
| `MaterialBehavior.resolve` | 793 | 24 % |
| `MaterialBehavior.destinations` | 766 | 23 % |
| the three together | 2752 | 82 % |

By top frame, 3275 samples are listed outside the idle worker threads: 1314 are
in `libswiftCore` and 649 in `libsystem_malloc` (together 60 %: reference
counting, access checks, heap allocation) and 1145 in the engine's own code.

The work is 1600 acting oil cells in 8 active chunks (of the 40 chunks in the
active region) at ticks 1000 and 10 000.

## Bound

Each 10 000-tick test asserts an upper limit on the instructions retired by its
timed ticks, at twice the basis:

| scene | basis | bound | timed range |
|---|---|---|---|
| fire over oil | 264 151 785 420 | 528 303 570 840 | ticks 2 to 10 000, without the checkpoint reads |
| idle cave | 53 452 284 938 | 106 904 569 876 | advances 1 to 10 000 after world generation, without the checkpoint reads |

The bases are release counts (`swift test -c release`) with Apple Swift 6.4.2
(swiftlang-6.4.2.1.9) for arm64-apple-macosx27.2, on Apple silicon with 4
performance and 4 efficiency CPUs, measured on the source tree of goal
`watchdog-cpu-bound-change`.

To print the current counts:

```sh
NOIRPX_SLOW_TESTS=1 swift test -c release --scratch-path .build --filter 'HeadlessWatchdogTests/testTenThousandTicks'
```

This is a bare `swift test` because `scripts/run-unit-tests.py` prints test
output only for failing batches, so a passing run through it shows no counts.
The bare command has no hung-test limit.

A basis moves after a compiler, toolchain or engine change that moves the count:
set it to the new release count. A change that pushes the count past the bound
needs a stated reason in its goal's `## Result` before the basis moves.

The bound is not in CPU time, because CPU time depends on where the scheduler
places the thread. Measured against a 45 000 ms thread-CPU bound over 10 000
ticks (for fire over oil, 9 999 timed advances after the first tick), with n = 1
in every cell:

| condition | fire over oil | idle cave |
|---|---|---|
| default priority | holds, 20 392 ms (2.2 x headroom) | holds, 3 417 ms |
| default priority, full suite in parallel | holds, 26 093 ms (1.7 x headroom) | holds, 4 993 ms |
| background priority | **fails**, 52 954 ms (1.18 x the bound) | holds, 10 113 ms |

The failing run has the thread entirely on efficiency cores at 1.65 GHz. Whether
a 45 000 ms thread-CPU bound holds with the thread entirely on efficiency cores
at 2.7 GHz is not measured.

## Earlier figures

These come from other runs, commits and machine states. They carry no core
placement or cycle data, so the cause above is not shown for them.

| source | figure |
|---|---|
| goal `fire-oil-watchdog-cost-cause`, Why | fire: about 16 s alone, about 45 s in a parallel slow-tier run, 67 to 69 s at background priority, 54 to 102 s in the 2026-12-05 report. Idle: about 8 s alone, over 60 s under load |
| `Goals/Merged/0.206.1.watchdog-load-robust-guard.md`, Result | fire: 16 063 ms |
| `Goals/Merged/0.249.0.slow-tier-failures.md`, Result | fire at background priority: 67 to 69 s and 68 to 69 s on two engines |
| this file at commit `6fdbe3c2` (runs of 2026-12-05, commits `f70c3a99` and `7315cbea`) | fire: 53.6 to 101.6 s over 16 runs; it cites about 24 s at 0.75.1, and 41.6 s alone and 51.3 s parallel on 2026-12-04 |

Several of these exceed the highest value measured here (52 954 ms). The idle
figure under load (over 60 s) is larger than any idle run here, and the idle
figure alone (about 8 s) is larger than the default-priority idle run here
(3 417 ms). The measurement that would explain them, P-core share and cycles for
those runs, does not exist.

## Reproduce

```sh
sh scripts/measure-fire-oil-watchdog.sh help
# from a normal terminal (scheduling priority 31 or higher):
sh scripts/measure-fire-oil-watchdog.sh default      # fire-default, idle-default, parallel
sh scripts/measure-fire-oil-watchdog.sh background   # fire-background, idle-background
sh scripts/measure-fire-oil-watchdog.sh profile
sh scripts/measure-fire-oil-watchdog.sh table
```

Each condition is also a command of its own: `fire-default`, `idle-default`,
`parallel`, `fire-background`, `idle-background`. `prepare` builds the probe copy
without running a condition. A shell below priority 31 gets the default
conditions refused (exit 3).

A real run of a condition happens once: the ledger `.goal/watchdog/runs/ledger.tsv`
and the prepared copy are keyed to `HEAD` and to the script, and the script
refuses a second run (exit 4). To run again, use a fresh checkout or remove
`.goal/watchdog`. Run nothing else in that checkout while a run is in flight.
`MEASURE_TICKS` from 20 to 5000 gives a validation run, which is not a
measurement.

## Limits

- One run per condition and scene. Run-to-run spread inside a condition is not
  measured.
- No run is `alone`: every one saw another test or build process (a
  `swift-frontend` in both default runs, `xcodebuild` and compilers in both
  background runs). `alone` is a sample at start, checkpoints and end, not a
  continuous watch. The single-scene runs start with one heavy slot, which does
  not stop other heavy jobs from starting alongside. The `others_*` record
  fields list what was seen; for the parallel run they can include processes
  that the suite itself starts, which the records do not tell apart.
- The parallel figures describe contention with the opening part of the suite
  run, not with the whole run. The probes start with the test phase, which lasts
  222 s with 8 jobs (`runner.log`). The idle probe's timed loop spans about the
  first 11 s of it and the fire probe's about the first 60 s (`wall_ms` 11 401
  and 59 516).
- The figures are for the tree of `main` commit `6fdbe3c2` and are not measured
  on a later one. Later commits on `main` change files under `Sources/`,
  `Sources/SimulationCore/Session/Simulation.swift` (which holds `advance`)
  among them. The instruction bases in Bound are from the tree of goal
  `watchdog-cpu-bound-change`, not from `6fdbe3c2`.
- Core placement is chosen by the scheduler and is not pinned. A different mix
  gives a different CPU time for the same condition.
- Evidence is from one local Mac. Other Macs, iPhone and CI are not verified.
- The records and the profile are in the git-ignored `.goal/watchdog` of the
  measuring checkout; the tables here are the committed copy.

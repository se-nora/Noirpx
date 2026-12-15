---
id: audio-contact-phased-overhead
title: Bound the cost of the audio contact sink on the phased schedule
status: inprogress
priority: 11
complexity: 4
track: perf
depends: [audio-material-contact-phased]
blocked-by: []
areas: [audio, sim-engine]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6 with the performance budget. The game ships the phased
schedule with an audio sink attached (`host-phased-schedule`), so the
`MaterialContact.classify` step runs for every acting cell of every shipped
frame. `audio-material-contact-phased` could not resolve the sink's cost: plain
p95 spreads were 13 to 54 ms on a loaded machine, and `water_oil_pool` was +6 to
+34 ms higher with the sink in all 3 pairs although it emits no events. PLAN.md
"Local Release results" records P95 spreads of 82% to 3607% between invocations
under load, so a
timing gate that needs a quiet machine cannot be assumed to resolve in the loop.
The allocation part of the answer does not depend on load.

## Scope

Files: `Sources/SimBenchmark` (read and run only unless an optimization is
needed), `Sources/SimulationCore/Session/PhasedWorker.swift` (`offerContact`)
and `MaterialContact.swift` for the optimization.

1. Deterministic part, first and always landed: Release
   `SimBenchmark --allocations` and `SimBenchmark --allocations --audio-sink`
   on this tree (there is no `--phased --allocations` mode; `--allocations`
   covers scan, phased 1 and phased 4), and `SimBenchmark --allocations` on the
   main parent of the `host-phased-schedule` delivery (commit fef8921d^ =
   ab501c07, delivery 0.294.0).
2. Timing part: Release `SimBenchmark --phased` against `--phased --audio-sink`,
   interleaved, at least 5 pairs at 4 workers, comparing process CPU time of the
   benchmark as well as p95 tick time. Before each block the pass checks the
   1-minute load and waits for it to fall below 2, in blocks of at most 4
   minutes. If it never falls below 2 within 20 minutes, the timing result is
   recorded as unresolved with its load averages and the goal still lands on
   part 1.
3. Only when a scene's median per-pair difference is resolvable (pair spread
   below the difference) and above 0.2 ms: profile and cut the per-cell sink
   cost (for example skip `classify` for cells whose material is not an actor)
   without changing which events are emitted.

Non-goals: new event kinds (`audio-contact-emitters` children), host changes,
wall-clock assertions in unit tests.

## Acceptance

- `--allocations` rows at 1 worker equal the parent's; 4-worker means are within
  2 allocations per tick.
- Per dense scene the result records the plain p95 spread, the median per-pair
  CPU-time and p95 difference, and the load averages, and each resolvable median
  is at most 0.2 ms; an unresolvable scene is recorded as unresolved, not as a
  pass.
- Any optimization leaves the emitted contact set and the golden digests
  unchanged: `AudioContactPhasedTests` and the golden digests pass unmodified.

## Result

Allocation part measured; timing part unresolved; parent comparison measured
(premise does not hold: parent differs on 27 of 27 rows, parent higher); no
optimization made. Showcase scenario: exempt (perf/tooling).

### Tooling delivered

`SimBenchmark --allocations --audio-sink` (a `CountingAudioPlayback` whose
`play` makes no heap allocation, pinned by a test) prints an `AUDIO_EVENTS=`
suffix and requires phased-1 and phased-4 to agree on digest and event count.
`scripts/measure-audio-sink-cost.py` has three subcommands: `pair` (load-gated
interleaved `--phased` / `--phased --audio-sink` pairs), `timing-summary` and
`allocation-table`. README documents the flag combinations.

### Measurement conditions

- Tree: HEAD 84f0edc56aa25b8dce2064b47b3255f5f8d0dd9d plus the uncommitted
  working-tree changes of this goal. Parent: `git rev-parse fef8921d^` =
  ab501c076d5124dce708761baa38f5b3aaf48d4b (delivery 0.294.0, `fef8921d` =
  fef8921dc7e3c392eed6fca19289de7870f930b7).
- Apple Swift 6.4.2 (swiftlang-6.4.2.1.9), target arm64-apple-macosx27.2.0,
  local Mac, 2026-12-15; the CPU brand string was not captured. Local numbers,
  not iPhone evidence.
- `swift run -c release --scratch-path .build SimBenchmark --allocations` and
  the same with `--audio-sink`, one after the other, stdout only to
  `.goal/alloc/tree-off.txt` and `.goal/alloc/tree-on.txt`; both exit 0, 27
  measured rows each (no `UNAVAILABLE`), `TICKS=540` after 60 to 70 uncounted
  ticks, depending on the scene (61 for the three dense scenes, 70 for the
  idle_cave scenes, 60 for the cave_run scenes).
- `rulesVersion` (`SaveCodec.rulesVersion`) is 22 at fef8921d^ and 25 on this
  tree; `git diff --shortstat fef8921d^ HEAD -- Sources/SimulationCore` reports
  93 files changed. A byte-equal parent row is therefore not expected.

### Allocation tables (tree-off and tree-on, ALLOCS_PER_TICK)

Output of `python3 scripts/measure-audio-sink-cost.py allocation-table
.goal/alloc/tree-off.txt .goal/alloc/tree-on.txt` (exit 0): "off" is the
`--allocations` table, "on" the `--allocations --audio-sink` table.

| Scene | MODE | WORKERS | off mean | off max | on mean | on max | delta mean | AUDIO_EVENTS |
|---|---|---|---|---|---|---|---|---|
| sand_avalanche | scan | 0 | 147338.10 | 170203 | 147338.10 | 170203 | +0.00 | 0 |
| sand_avalanche | phased | 1 | 69828.25 | 87138 | 69828.25 | 87138 | +0.00 | 0 |
| sand_avalanche | phased | 4 | 69866.74 | 87176 | 69866.25 | 87176 | -0.49 | 0 |
| water_oil_pool | scan | 0 | 2442386.35 | 3130660 | 2442386.35 | 3130660 | +0.00 | 0 |
| water_oil_pool | phased | 1 | 1150646.69 | 1620125 | 1150646.69 | 1620125 | +0.00 | 0 |
| water_oil_pool | phased | 4 | 1150688.60 | 1620169 | 1150688.88 | 1620169 | +0.28 | 0 |
| fire_oil_burn | scan | 0 | 2878987.99 | 3927931 | 2878987.99 | 3927931 | +0.00 | 256 |
| fire_oil_burn | phased | 1 | 1319549.64 | 2429800 | 1319549.70 | 2429800 | +0.06 | 3744 |
| fire_oil_burn | phased | 4 | 1319587.71 | 2429839 | 1319587.73 | 2429839 | +0.02 | 3744 |
| idle_cave | scan | 0 | 3709.21 | 4003 | 3709.21 | 4003 | +0.00 | 72 |
| idle_cave | phased | 1 | 1856.91 | 2216 | 1856.91 | 2216 | +0.00 | 57 |
| idle_cave | phased | 4 | 1889.72 | 2249 | 1890.41 | 2249 | +0.69 | 57 |
| cave_run | scan | 0 | 3725.67 | 4118 | 3725.67 | 4118 | +0.00 | 250 |
| cave_run | phased | 1 | 1713.11 | 2180 | 1713.13 | 2180 | +0.02 | 360 |
| cave_run | phased | 4 | 1746.73 | 2214 | 1748.07 | 2215 | +1.34 | 360 |
| idle_cave_512x256 | scan | 0 | 14361.52 | 16396 | 14361.54 | 16396 | +0.02 | 671 |
| idle_cave_512x256 | phased | 1 | 6889.03 | 9078 | 6889.03 | 9078 | +0.00 | 604 |
| idle_cave_512x256 | phased | 4 | 6925.61 | 9115 | 6924.59 | 9117 | -1.02 | 604 |
| cave_run_512x256 | scan | 0 | 14437.67 | 15978 | 14437.68 | 15978 | +0.01 | 289 |
| cave_run_512x256 | phased | 1 | 7310.05 | 8937 | 7310.06 | 8937 | +0.01 | 332 |
| cave_run_512x256 | phased | 4 | 7347.39 | 8976 | 7345.56 | 8970 | -1.83 | 332 |
| idle_cave_1024x512 | scan | 0 | 31119.51 | 34356 | 31119.52 | 34356 | +0.01 | 484 |
| idle_cave_1024x512 | phased | 1 | 15333.62 | 19089 | 15333.63 | 19089 | +0.01 | 460 |
| idle_cave_1024x512 | phased | 4 | 15371.66 | 19127 | 15370.46 | 19126 | -1.20 | 460 |
| cave_run_1024x512 | scan | 0 | 33764.12 | 44241 | 33764.18 | 44241 | +0.06 | 1221 |
| cave_run_1024x512 | phased | 1 | 16842.69 | 24466 | 16842.76 | 24466 | +0.07 | 1253 |
| cave_run_1024x512 | phased | 4 | 16880.22 | 24503 | 16880.97 | 24505 | +0.75 | 1253 |

Script findings printed after the table:

```
FINDING phased-1 fire_oil_burn delta=+0.06
FINDING phased-1 cave_run delta=+0.02
FINDING phased-1 cave_run_512x256 delta=+0.01
FINDING phased-1 idle_cave_1024x512 delta=+0.01
FINDING phased-1 cave_run_1024x512 delta=+0.07
```

No `RECHECK`: no phased-4 delta exceeds 2 per tick (largest magnitude 1.83, on
`cave_run_512x256`). The parent columns are in the next section.

Equivalence checks on the same two files: every DIGEST in tree-on equals the
same row in tree-off (27 of 27); phased-1 and phased-4 `AUDIO_EVENTS` are equal
in every scene (sand_avalanche 0/0, water_oil_pool 0/0, fire_oil_burn 3744/3744,
idle_cave 57/57, cave_run 360/360, idle_cave_512x256 604/604, cave_run_512x256
332/332, idle_cave_1024x512 460/460, cave_run_1024x512 1253/1253).

### Parent comparison: measured, premise does not hold

`fef8921d^` (ab501c076d5124dce708761baa38f5b3aaf48d4b) was built in the detached
worktree `/Users/nora/Noirpx-worktrees/audio-contact-phased-overhead-parent`
(`swift build -c release --product SimBenchmark --scratch-path .build`, exit 0),
and `swift run -c release --scratch-path .build SimBenchmark --allocations`
there wrote `.goal/alloc/parent.txt` (27 rows, exit 0). `python3
scripts/measure-audio-sink-cost.py allocation-table .goal/alloc/tree-off.txt
.goal/alloc/tree-on.txt .goal/alloc/parent.txt` (exit 0) wrote
`.goal/alloc/table-with-parent.md` (the 27-row table above plus `parent mean`,
`parent max` and `parent == off`) and ended with:

```
PARENT_DIFFERS 27 rows
```

`parent == off` is `no` on all 27 rows and the parent mean is above the tree-off
mean on all 27. Parent minus tree-off mean, allocations per tick: phased-1 from
+169.56 (`sand_avalanche`) to +573055.45 (`water_oil_pool`); phased-4 from
+167.39 (`sand_avalanche`) to +573055.67 (`water_oil_pool`); scan from +150.76
(`sand_avalanche`) to +983210.31 (`fire_oil_burn`). Parent and tree-off DIGEST
are equal on all 27 rows. Examples: `sand_avalanche` phased-1 69997.81 against
69828.25; `fire_oil_burn` scan 3862198.30 against 2878987.99.

### Timing: unresolved

`python3 scripts/measure-audio-sink-cost.py pair --out .goal/timing` waited
1200 s for the 1-minute load to fall below 2.0 and exited 3 with `UNRESOLVED
load=25.92/20.53/17.10 waited=1200s`. 81 samples 15 s apart (18:51:57 to
19:11:57): 1-minute load min 6.80, median 17.07, max 29.91. The cause of the load
was not verified (`load-samples.tsv` records only load averages); this session
ran at low priority. No pair was
recorded, so `sand_avalanche`, `water_oil_pool` and `fire_oil_burn` have no
plain P95 spread, no median per-pair P95 difference and no PRI value. Process
CPU time is not separable per scene (`/usr/bin/time -l` reports one figure for a
whole `--phased` invocation of five scenes and four schedules); this goal reads
"process CPU time of the benchmark" as whole-invocation CPU, which the summary
prints once. `timing-summary` verdict for all three scenes: `unresolved (load
gate)`. No scene is `resolved > 0.2 ms: optimize`, so Scope item 3 was not
triggered and no optimization was made. Rerun on an idle machine:
`python3 scripts/measure-audio-sink-cost.py pair --out .goal/timing` (up to five
pairs, stop at the first exit 3), then `python3
scripts/measure-audio-sink-cost.py timing-summary --out .goal/timing`. The
follow-up goal `audio-sink-cost-instructions-per-scene` (`Goals/Todo/`) measures
the sink's cost in instructions retired, because wall-clock timing could not be
resolved under load.

### Acceptance

1. `--allocations` rows at 1 worker equal the parent's; 4-worker means within 2:
   **not met: premise does not hold** (parent differs on 27 of 27 rows, parent
   higher; rules 22->25 across 93 changed `SimulationCore` files). Parent minus
   tree-off mean: +169.56 to +573055.45 at 1 worker, +167.39 to +573055.67 at 4
   workers; `PARENT_DIFFERS 27 rows`, `.goal/alloc/table-with-parent.md`. The
   tree allocates less than the parent, and the digests are equal on all 27
   rows. The cause of the lower tree counts is not isolated; no follow-up goal
   is opened for it, because the parent is higher and the sink's own cost is the
   sink-on minus sink-off delta. That delta is the evidence for the sink: the
   4-worker sink-on minus sink-off mean delta
   lies between -1.83 and +1.34 on every scene (within 2). At 1 worker the
   sink-on minus sink-off delta is not zero on five scenes (**not met**,
   0.01 to 0.07 per tick, listed above); follow-up goal
   `audio-sink-allocation-delta-phased-1`.
2. Per dense scene: plain p95 spread, median per-pair CPU and P95 difference and
   load averages recorded; each resolvable median at most 0.2 ms: **unresolved**
   for `sand_avalanche`, `water_oil_pool` and `fire_oil_burn` (load gate never
   opened; load averages recorded above). Recorded as unresolved, not as a
   pass. Per-scene CPU is not separable (whole-invocation CPU only).
3. Optimization leaves the emitted contact set and golden digests unchanged:
   **met** vacuously: no optimization was made and `Sources/SimulationCore` has
   no change in the working tree. The tree-on digests equal the tree-off
   digests on all 27 rows.

### Tooling validation (scripts run on `.goal` fakes, 2026-12-15)

`python3 scripts/measure-audio-sink-cost.py timing-summary --out .goal/validate`
(five fake pairs, canned P95: sand_avalanche identical, water_oil_pool +100 us,
fire_oil_burn +500 us), exit 3 because one scene is unresolved:

```
| Scene | pairs | plain P95 (us) | sink P95 (us) | plain P95 spread (ms) | median P95 diff sink-plain (ms) | verdict |
|---|---|---|---|---|---|---|
| sand_avalanche | 5 | 1000, 1020, 1040, 1010, 1030 | 1000, 1020, 1040, 1010, 1030 | 0.040 | +0.000 | unresolved (spread) |
| water_oil_pool | 5 | 2000, 2020, 2040, 2010, 2030 | 2100, 2120, 2140, 2110, 2130 | 0.040 | +0.100 | resolved <= 0.2 ms |
| fire_oil_burn | 5 | 3000, 3020, 3040, 3010, 3030 | 3500, 3520, 3540, 3510, 3530 | 0.040 | +0.500 | resolved > 0.2 ms: optimize |

whole-invocation CPU (user+sys of one `--phased` run, all scenes and schedules; not separable per scene): plain spread 0.000 s, median per-pair diff sink-plain +0.000 s, not resolvable
load 1-min min/median/max: run starts 6.64/7.04/7.14, gate samples 6.64/7.04/7.14; total gate wait 0 s; PRI values 31
```

`allocation-table .goal/alloc/off.txt .goal/alloc/on.txt .goal/alloc/parent.txt`
on handcrafted files (exit 0): rows with and without a parent row, a parent
`UNAVAILABLE` row and an absent key; ends with `FINDING phased-1
fire_oil_burn delta=+0.25`, `RECHECK phased-4 fire_oil_burn delta=+3.50` and
`PARENT_DIFFERS 3 rows`. With `.goal/alloc/bad-on.txt` (exit 1):

```
error: key sets differ: only in OFF ['cave_run_1024x512 phased 4'], only in ON []
SINK_CHANGED_DIGEST sand_avalanche scan 0
availability differs OFF vs ON: sand_avalanche phased 1
ON has no AUDIO_EVENTS: sand_avalanche phased 4
AT_TICK differs OFF vs ON: cave_run_1024x512 phased 1 77 vs 78
```

`pair --out .goal/validate-gate-r --binary .goal/fake-simbenchmark.sh
--load-threshold 0 --wait-cap-seconds 1` (exit 3): `UNRESOLVED
load=39.07/21.86/17.93 waited=1s`. The failure-path runs of the
brief 2 validation (directories `.goal/validate-digest`, `validate-exit`,
`validate-few`, `validate-noevents`, `validate-noline` and `validate-plainev`)
were not rerun for this record. `python3 scripts/check-test-inventory.py`: `inventory: ok (19
files with skip points, 29 skip points, all listed)`.

### Notes for the merge

- `Goals/Todo/bench-cave-run-1024-outcome.md` touches the same files
  (`Sources/SimBenchmark/AllocationBenchmark.swift`, its tests, README and
  PLAN.md allocation text): possible merge overlap.
- Showcase scenario: exempt (perf/tooling).

### Not verified

- All timing: plain P95 spread, median per-pair P95 and CPU differences,
  PRI at run time (no pair ran).
- The CPU brand of the machine; iPhone behaviour (no device work was asked).
- Hypothesis for the 1-worker deltas (unverified): `fireCadence =
  fireCadence.filter` every 10 ticks and growth of `fireCadence[bucket]` in
  `drainContactCandidates` (`MaterialContact.swift:140-154`); see the follow-up
  goal.

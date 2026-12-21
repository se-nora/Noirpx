---
id: audio-sink-allocation-delta-phased-1
title: Remove the audio sink's heap allocations at one phased worker
status: inprogress
priority: 20
complexity: 3
track: perf
depends: [audio-contact-phased-overhead]
blocked-by: []
areas: [audio, sim-engine]
runner: claude
---

## Why

PLAN.md pillar 6 with the performance budget. `audio-contact-phased-overhead`
measured `SimBenchmark --allocations` against `--allocations --audio-sink` (the
sink is a `CountingAudioPlayback` whose `play` makes no heap allocation). At one
phased worker the sink-on mean is not equal to the sink-off mean on five scenes
(heap allocations per tick, 540 counted ticks, 84f0edc5, local Mac, Swift
6.4.2, 2026-12-15):

| Scene | off mean | on mean | delta mean |
|---|---|---|---|
| fire_oil_burn | 1319549.64 | 1319549.70 | +0.06 |
| cave_run | 1713.11 | 1713.13 | +0.02 |
| cave_run_512x256 | 7310.05 | 7310.06 | +0.01 |
| idle_cave_1024x512 | 15333.62 | 15333.63 | +0.01 |
| cave_run_1024x512 | 16842.69 | 16842.76 | +0.07 |

`sand_avalanche`, `water_oil_pool`, `idle_cave` and `idle_cave_512x256` show
+0.00 at one worker. The deltas are small (0.01 to 0.07 per tick, under 1 in
80,000 of the mean), but a sink whose `play` does not allocate should add
exactly zero at one worker, where no scheduling noise exists.

Hypothesis, unverified: `fireCadence = fireCadence.filter` runs every 10 ticks
and rebuilds the dictionary, and `fireCadence[bucket]` grows in
`drainContactCandidates` (`Sources/SimulationCore/Session/MaterialContact.swift`
lines 140-154). Neither has been profiled against these rows.

## Scope

- Find the allocation source with an allocation profile of the five scenes at
  one worker (not by reading code alone), then confirm or reject the hypothesis.
- Remove or reserve the allocation without changing which contacts are emitted
  or their order.

Non-goals: new event kinds, host changes, timing work (the sink's cost in
instructions retired is the goal `audio-sink-cost-instructions-per-scene`; the
wall-clock timing is a separate rerun of
`scripts/measure-audio-sink-cost.py pair`).

## Acceptance

- `SimBenchmark --allocations --audio-sink` minus `SimBenchmark --allocations`
  at one worker is 0.00 on every scene, or each remaining delta is explained in
  `## Result`.
- `AudioContactPhasedTests` and the golden digests pass unmodified.
- `python3 scripts/measure-audio-sink-cost.py allocation-table` over the two
  runs prints no `FINDING` line for the cases that were removed.

## Result

Profile (not by code reading; .goal/profile/report.txt, a temporary profile test with a per-tick size histogram, removed from the branch): the one-worker sink allocation is exactly one dictionary-sized allocation near the end of a tick on the calling thread. H1 (the `fireCadence = fireCadence.filter { ... }` rebuild on every tenth tick) and H2 (regrowth of that dictionary by the inserts of the following ticks) are confirmed. H3 (copy-on-write of the worker or context copy) and H4 (candidate buffer growth) are rejected. Per-tick mean deltas in the profile: fire_oil_burn 0.0611, cave_run 0.0148, cave_run_512x256 0.0056, idle_cave_1024x512 0.0093, cave_run_1024x512 0.0222, control sand_avalanche 0.

Fix: `fireCadence` and its new session-only prune scratch `expiredFireBuckets` are reserved once, on the first material pass with a sink, to `MaterialContact.fireCadenceCapacity` = 320 entries (at most 20 ticks of at most 16 burning events live just before a prune); the every-tenth-tick prune collects the expired buckets and removes them in place (same keep predicate as the old filter), so nothing reallocates. Without a sink nothing is reserved. Contacts emitted and their order are unchanged: the new test `testBurningContactSequenceMatchesPreFixReference` compares the sequence at 1 and 4 workers with a reference recorded on the unfixed `filter` code. After the rebase onto main (lava-quench-heat-budget, rulesVersion 32) the scene's contact sequence changed, so the reference is now count 253, hash 0x012ca6fff8c7929d, recorded by running the test with the fix temporarily reverted (the pre-fix code gives it at 1 and 4 workers, so the fix is neutral); the earlier base gave 124 and 0x100d5ab74071799f on both the pre-fix and the fixed code. The merge gate caught the stale reference after the rebase. `--allocations --audio-sink` was restored first (commit 1d79ff61b).

Measured (release SimBenchmark, same machine, .goal/alloc/before-table.md and after-table.md): before, FINDING rows at phased-1: fire_oil_burn +0.06, cave_run +0.01, cave_run_512x256 +0.01, idle_cave_1024x512 +0.01, cave_run_1024x512 +0.03. After: +0.00 on all nine scenes at one worker, and the on and off mean, max and digest columns are identical; `allocation-table` prints no FINDING and no RECHECK. At four workers the deltas lie between -0.19 and +1.06 (all within the script's 2.0 threshold; before the fix several 4-worker rows exceeded it, +2.17 to +4.42, as thread-scheduling noise that the one-worker fix does not target).

Acceptance: (1) met, delta 0.00 on every scene at one worker. (2) met: AudioContactPhasedTests, AudioContactDetectionTests and GoldenDigests files are unmodified and pass (focused run 71 passed; `scripts/checks.sh --quick` exit 0 with 4193 xctest, 65 swift-testing, warning gate PASS). (3) met, no FINDING line.

Tests: `AudioContactCadenceAllocationTests` (6 tests). The per-tick sink test was red on the unfixed code (9 failing ticks, +1 allocation each (the contact-sequence test, which ran then only to record its reference values, accounts for the other 4 failures), .goal/profile/prefix-test1-red.log). It tolerates up to 2 stray calling-thread allocations over 120 ticks because one `--quick` run under 8-job load showed a single stray allocation on the sink-free side (58 vs 59 at tick 137); the benchmark's identical means and maxes are the strict evidence, and the other five tests pin the capacity and the prune exactly.

Showcase scenario: exempt (performance-only pass, no visible or behavioral change). Visual check: PASS recorded (muted headless Release app: title, Cave Run, sandbox "Lava meets water"); fire or lava touching water inside a real Cave Run was not driven.

Unverified: local Mac only, not iPhone; a debug-configuration run of the cadence allocation tests (release only); no audio output (muted, counting sink); the 4-worker rows are not zero and not claimed to be.

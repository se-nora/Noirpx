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

Written at delivery.

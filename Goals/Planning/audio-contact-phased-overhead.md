---
id: audio-contact-phased-overhead
title: Measure phased contact-detection overhead on a quiet machine
status: planning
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

audio-material-contact-phased could not resolve the cost of an attached sink:
plain p95 spreads were 13 to 54 ms on a loaded machine. `water_oil_pool` was +6
to +34 ms higher with the sink in all 3 pairs although it emits no events, which
may be the classify step running for every acting oil cell. host-phased-schedule
attaches the sink in the game, so this should be measured before it.

## Scope

- Release `SimBenchmark --phased` against `--phased --audio-sink`, interleaved,
  at least 5 pairs at 4 workers, with 1-minute load below 2.
- Rerun `SimBenchmark --allocations` on the delivered tree and on the main parent
  of that delivery.
- If a scene's median p95 difference is resolvable and above 0.2 ms, profile and
  cut the per-cell sink cost without changing which events are emitted.

## Acceptance

- Per dense scene, the plain p95 spread, the median per-pair p95 difference and
  the load averages are recorded, and every resolvable median is at most 0.2 ms.
- Phased `--allocations` rows at 1 worker equal the parent's; 4-worker means are
  within 2 allocations per tick.
- `AudioContactPhasedTests` and the golden digests pass unmodified.

## Result

(not started)

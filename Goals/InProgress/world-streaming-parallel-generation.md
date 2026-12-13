---
id: world-streaming-parallel-generation
title: Generate streamed chunks ahead on background workers
status: inprogress
priority: 5
complexity: 8
track: perf
depends: [world-streaming, world-streaming-host-priority-residency]
blocked-by: []
areas: [streaming, sim-engine, worldgen]
runner: claude
---

## Why
`StreamedWorld` generates every chunk it installs on the simulation thread,
inside the tick: up to 4 chunks per focus step and 8 per priority step. PLAN.md
("Open decisions and risks") records that generation runs on the tick until
this goal. On the development Mac a 64 × 64 chunk takes about 74 µs (P50), so
the cost is small today, but it grows with every material and structure the
generator gains (`world-streaming-biome-content`), and it is the part of a
streaming step that needs no simulation state: the generator is a pure
function of seed and cell. Moving it off the tick keeps install ticks flat and
is the owner's stated direction (near chunks first, parallel generation
later). Serves PLAN.md pillar "Scale and performance".

## Scope
- `Sources/SimulationCore/Session/StreamedWorld.swift` and a new pre-generation
  component in `Sources/SimulationCore`: background workers generate chunk
  content for chunks the camera is about to need (the load band of the priority
  step, extended in the direction of travel), into a bounded cache. A streaming
  step takes content from the cache when present and generates on the tick
  otherwise. Only installs touch the simulation; install order, eviction and
  the replay digests are identical with pre-generation on and off, and
  independent of worker timing.
- The cache is bounded in chunks and counted against the memory ceilings; an
  entry is dropped when its chunk leaves the keep range.
- `Sources/SimBenchmark/StreamingPriorityBenchmark.swift`: reports generation
  time spent on the tick thread and the cache hit rate, with pre-generation on
  and off.
- `StreamedWorld.maxFocusStepPerTick` rises only if the visibility inequality
  in `docs/interfaces/world-streaming.md` is re-proven for the new value;
  otherwise it stays and the Result says so.
- Docs: `docs/interfaces/world-streaming.md` (generation ownership, cache
  bound) and PLAN.md (the "generation runs on the tick" risk).
- Non-goals: parallel installs or parallel simulation of the streamed world,
  installing `.low` or `.frozen` chunks, changes to generator output.

## Acceptance
- The streamed replay goldens (`StreamedWorldReplayTests`,
  `StreamedWorldPriorityReplayTests`, `StreamedRunReplayTests`) are unchanged,
  and a test runs the same script with pre-generation on and off and with a
  worker that is artificially delayed, and gets byte-identical digests.
- A ThreadSanitizer run of the pre-generation tests reports no race.
- `SimBenchmark --streaming-priority` passes with pre-generation on; its output
  gives tick-thread generation time and p99/max tick time for on and off from
  the same session. The numbers are recorded as local Mac results whatever they
  are; a result that shows no gain is recorded as such, not hidden.
- The cache never holds more than its stated bound (test), and RSS growth in
  the benchmark stays under the existing 128 MiB limit.
- Showcase scenario: exempt (performance pass, no visible change).

## Result
`StreamedWorld` now pre-generates chunk content on two background workers
(`ChunkPregenerator`), on by default. A streaming step takes a stored chunk,
then a cached one, and generates on the tick otherwise; installs, eviction,
replay digests and step reports are identical with pre-generation off, on and
delayed (tests), and the replay goldens and scenario fingerprints are unchanged.

`SimBenchmark --streaming-priority` on the development Mac (unpaced, one run per
mode, load average 4.7 to 7.1), on against off: tick P50 84 against 73 µs, P95
151 against 587, P99 268 against 620, max 747 against 953; tick-thread
generation 15.9 against 544.9 ms; cache hit rate 97.6 %; RSS growth 24 MiB with
pre-generation on (limit 128). P50 is higher with it on. 235 of 9639 installs
were still generated on the tick, and jumps and reversals can always be.
ThreadSanitizer: 0 warnings.

The cache has its own bound (64 chunks, 4,980,736 bytes, up to 2 more in
flight) outside the residency ceilings. `maxFocusStepPerTick` stays 8: the
visibility inequality was not re-proven for a higher value.

Unverified: iPhone performance, thermals, power and memory; the cache hit rate
in the paced app.

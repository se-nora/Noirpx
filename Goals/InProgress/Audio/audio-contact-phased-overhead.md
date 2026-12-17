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
   `SimBenchmark --phased --allocations` on this tree and on the main parent of
   the `host-phased-schedule` delivery (commit fef8921d^, delivery 0.294.0).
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

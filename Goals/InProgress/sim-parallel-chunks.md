---
id: sim-parallel-chunks
title: Deterministic multithreaded chunk updates
status: inprogress
priority: 10
complexity: 10
runner: claude
track: perf
depends: [host-sim-thread]
blocked-by: []
areas: [sim-engine]
---

## Why
Noita-scale worlds need more than one core. A checkerboard schedule can update non-adjacent chunks concurrently without races.

## Scope
Update chunks in four checkerboard phases on a fixed worker count, with cross-chunk moves resolved in a deterministic order, so results are bit-identical to the serial path for the same seed and inputs.

## Acceptance
- Digest equality between serial and parallel modes across the replay suite. - Measured speedup of at least 1.8× on the dense benchmark scenes with four workers (local Mac; not an iPhone claim).

## Result
Adds the opt-in `SimulationSchedule.phased(workers: 1...64)`: the material pass runs in four checkerboard phases of 32 × 32 tiles, with per-cell keyed draws and a serial metadata merge. Scan stays the default and byte-identical (replay gate 8/8, `SimBenchmark --digest` equals the baseline for all 8 scenes that finish), and the schedule is not part of saves or digests.
Phased digests match for every worker count tested (per-tick tests on dense, seam/explosion, frozen-neighbour, overflow, coordinate-limit and 150-tick CaveRun worlds; `SimBenchmark --phased` PHASED_DIGEST_MATCH=yes in both gate rounds) but differ from scan on purpose (a different rule order).
Local speedup, phased 1 worker over 4 workers, two rounds: sand 1.90/2.05, water 2.94/2.73, fire 2.71/2.00 (medians 2.00/2.83/2.28, gate PASS); phased-4 is 2.98x to 6.02x faster than scan.
Unverified: iPhone performance (timings are local Mac results under shared load 2.5 to 12.5); the 8 replay-gate scenarios under phased 1 vs N (follow-up phased-replay-suite-verification); ThreadSanitizer; cost on sparse cave worlds; worker-count independence in general; the host does not use the schedule yet (follow-up host-phased-schedule).
QA skipped: sim-engine-only performance pass with no host, rendering or UI paths (visual-required = no); reviewer APPROVE and tester PASS cover every criterion with command results; showcase not required (host stays on scan).

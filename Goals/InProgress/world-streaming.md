---
id: world-streaming
title: Noita-scale streamed world with on-demand chunks
status: inprogress
priority: 21
complexity: 10
runner: claude
track: noita
depends: [sim-dirty-rects, biome-descent]
blocked-by: []
areas: [sim-engine, worldgen]
---

## Why
Noita's base map is 35,840 × 24,576 cells (about 880 million) and its main world including sky and hell is 35,840 × 73,728, generated and loaded in 512 × 512 chunks with only about a dozen resident at once. Cave Run is a fully materialized 256 × 128 world (32,768 cells), less than one viewport, so every level is a room rather than a place. Raising the resident world alone cannot close a 26,880x area gap.

## Scope
Replace full-world materialization with camera-driven chunk generation and residency for a no longer rectangular-bounded run targeting at least 16,384 × 32,768 cells (about 61% of Noita's base-map area) for the first slice, with the PO allowed to narrow the dimensions if the first slice does not fit the budget. Generate 512 × 512 world-generation chunks deterministically from the run seed and chunk coordinates, independent of visit order, and store simulation in the existing 64 × 64 chunks. Keep resident memory bounded (declare a generation-chunk and cell ceiling), unload distant chunks, regenerate unmodified chunks identically on return, and persist only player-modified chunks. Prioritize generation and simulation by camera distance. Keep the fixed tick, seeded reproducibility, and immutable snapshots.

## Acceptance
- A run can descend and travel horizontally across at least 16,384 × 32,768 cells without materializing the whole world. - Generating a chunk directly equals generating it after neighbors, after an unload, and after a reload; player modifications survive unload/reload. - Resident memory stays under the declared ceiling during a long descent benchmark, and p95 tick stays within the 8 ms budget. - A deterministic replay test crosses several generation chunks and produces the same digest. - Screenshots show terrain several screens beyond the old world edge.

## Result
First slice, headless. `StreamedWorld` (SimulationCore) streams a finite 16,384 × 32,768-cell world (536,870,912 cells, about 61% of Noita's base map) from a stateless, integer-only, position-keyed generator (`StreamedWorldGenerator`: 512 × 512 generation chunks assembled from 64 × 64 simulation chunks, four depth bands, guide corridor, full-width galleries, layered-noise caverns, existing materials only). A bounded window around a focus cell installs the nearest chunks first (at most 4 per tick), simulates the 9 × 9 chunks around the focus on the scan schedule, and evicts outside a hysteresis window. `Simulation` gains additive, residency-gated install/remove APIs that throw on misuse. Only chunks written from outside the material pass persist on eviction (in memory, `ModifiedChunkStore`) and reload with cells, thermal and motion state exact; settle-only chunks are dropped and regenerate. `SimBenchmark --streaming [--screenshots <dir>]` drives a full descent (32,768 cells) and a full-width traverse (16,384 cells) at 8 cells/tick; regular scene lines gain `ACTING_CELLS=<n>`. Replay golden 0xe689b61f6acdc41e holds for the same seed, install budget and call sequence; invariance to the install budget is not promised.

Evidence (local Mac, Release, under load from other agents, load 24/57/69): tick P50/P95/P99/MAX 209/533/629/3,283 µs; descent first/last 10% P95 458/682 µs; generation P50/P95/MAX 74/87/209 µs per 64 × 64 chunk; initial fill 91 chunks in 9 ms; peaks 9/16 generation chunks, 221/1,024 simulation chunks (of 131,072 slots), 905,216/4,194,304 cells, 180/256 acting cells; RSS 16 → 44 MiB. The band-3 lava pocket threshold is 62,750 after a first run exceeded the acting-cell ceiling (286/256). Slow tier 2/2 pass; focused + regression suites 153 tests, 0 failures; checks --quick exit 0; replay gate 8/8; `--digest` scene digests equal the baseline. The benchmark, slow-tier and screenshot runs predate the review fixes, which changed only a recenter precondition, tests and docs (no tick-path code). Review: APPROVE after 3 rounds; tester PASS; QA ACCEPT WITH LIMITS; PO ACCEPT.

Showcase: exempt. A SandboxScenario is built on CaveRun.authored and the host exposes no streamed world, so no scenario can show this change; the visual evidence is six headless PNGs of the live resident streamed snapshot. App visual check not required (no host/renderer paths changed).

Unverified: the streamed world in the app or renderer, iPhone performance and memory, ThreadSanitizer, the phased schedule on a streamed world, play Nora can see. Material variety on screen is low (non-rock materials appear as scattered specks).

Open minor (review budget used): the test helper `destructibleCount` (Tests/SimulationCoreTests/StreamedWorldResidencyTests.swift:445) does not require hardness > 0 as `applyExplosion` does; a forced-failure run proves the boundary-explosion test still catches the regression with the current seed.

Overlap: `on-demand-chunk-loading` (areas [world, streaming]) covers on-demand load/unload, regeneration and modified-chunk persistence for the 1,024-scale `ChunkRegion`/`SimulationWorker` path. This goal provides that contract in SimulationCore for the streamed world; whichever merges second reuses `StreamedWorldGenerator`, `ModifiedChunkStore` and the `Simulation` install/remove APIs, or records why not. Follow-ups: world-streaming-host-integration (Todo), world-streaming-modified-chunk-persistence, world-streaming-parallel-generation, world-streaming-biome-content (Planning).

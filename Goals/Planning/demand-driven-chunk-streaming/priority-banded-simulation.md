---
id: priority-banded-simulation
title: Priority-gated simulation tick for chunk bands
status: planning
priority: 30
complexity: 7
track: perf
depends: [chunk-priority-tracker]
blocked-by: []
areas: [sim-engine]
group: demand-driven-chunk-streaming
runner: claude, opencode
---

## Why

PO direction: *"Update fat chunks only on demand."* `Simulation.advance(activeChunks:)` currently simulates every active chunk every tick. Priority bands let critical chunks tick every frame while high/low bands tick at reduced rates and frozen chunks not at all, cutting per-tick work for distant regions.

## Scope

- `Simulation.advance(activeChunks:priorities:tick:)` overload accepting `[ChunkPosition: ChunkPriority]` and current tick index.
- Critical chunks: simulated every tick. High: every 2nd tick (30 Hz effective at 60 Hz). Low: every 6th tick (10 Hz effective). Frozen: never simulated.
- Per-chunk tick counters stored in `Simulation` (private, reset on new run).
- Only chunks due this tick enter the active-chunks list; others are skipped but remain in memory.
- Deterministic replay: critical-path chunks produce identical results to full-sim baseline for the same seed and inputs.
- Unit tests: band gating, determinism, boundary chunks at distance transitions.

Out of scope: parallel band processing (the phased schedule already parallelizes the tick), chunk loading (see `on-demand-chunk-loading`).

## Acceptance

- [ ] `Simulation.advance` accepts priorities and simulates only due bands each tick.
- [ ] Critical path (viewport + margin) deterministic replay matches full-sim baseline digest.
- [ ] High band effective rate 30 Hz, low band 10 Hz, frozen band 0 Hz under steady camera.
- [ ] `goalq.py validate` passes.

## Rewrite before dispatch
The premise is weak now that the phased schedule parallelizes the tick. Decide the `demand-driven-chunk-streaming` group first.
Fix this, then remove this section, before moving the goal to Todo.

## Result

Written at delivery: merge summary and unverified dimensions.
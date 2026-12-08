---
id: sim-explosion-queue-ring
title: Ring buffer for pending explosions
status: planning
priority: 30
complexity: 4
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why
`pendingExplosions: [ExplosionInput]` grows and shifts per tick. Explosion chains append contents and process FIFO, causing array reallocation and `removeFirst()` shifts. A fixed-capacity ring buffer eliminates growth/shift allocations while preserving FIFO order and chain-depth semantics.

## Scope
- Add `Sources/SimulationCore/Session/ExplosionRingBuffer.swift` with fixed-capacity ring buffer (capacity ≥ `maxChainDepth * maxExplosionsPerCell`).
- Replace `Simulation.pendingExplosions` array storage with `ExplosionRingBuffer`.
- Keep public `processPendingExplosions` API unchanged.
- Clear ring buffer at end of each tick.
- Preserve explosion chain depth cap and digest.

## Acceptance
- Instruments (Release): 0 array growth/shift allocations from `pendingExplosions` per tick.
- Explosion chain depth ≤ `maxChainDepth` behaves identically.
- Digests identical across all `SimBenchmark` scenes.
- `ExplosionRingBufferTests`: wrap, depth cap, FIFO order.
- P95 tick ≤ 3.5µs (baseline 2.7µs); P50/P95/MAX recorded in PLAN.md.

## Rewrite before dispatch
It refers to `maxExplosionsPerCell`, which does not exist in `Sources/`.
Fix this, then remove this section, before moving the goal to Todo.

## Result

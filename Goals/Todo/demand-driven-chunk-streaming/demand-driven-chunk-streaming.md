---
id: demand-driven-chunk-streaming
title: Demand-driven chunk streaming
status: todo
priority: 40
complexity: 3
track: perf
depends: [chunk-priority-tracker, priority-banded-simulation, on-demand-chunk-loading, parallel-priority-bands, inconsistent-state-tolerance]
blocked-by: []
areas: [world, streaming, sim-engine]
group: demand-driven-chunk-streaming
---

## Why

PO direction: *"World can be inconsistent. Prioritize close chunks, update fat chunks only on demand. Parallelize calculations."* Current `world-streaming` assumes consistent simulation. This implements explicit demand-driven policy: viewport chunks at full rate, nearby at reduced rate, distant frozen until needed. Unlocks Noita-scale vertical descent.

## Scope

Parent goal grouping five sub-goals under `Goals/Todo/demand-driven-chunk-streaming/`:

1. `chunk-priority-tracker` — `ChunkPriority` enum + `ViewportTracker` assigning priority bands by camera distance.
2. `priority-banded-simulation` — `Simulation.advance` gated by priority band (critical every tick, high every 2nd, low every 6th, frozen never).
3. `on-demand-chunk-loading` — `ChunkRegion` loads/chunks stored on demand as the camera moves.
4. `parallel-priority-bands` — priority bands processed in parallel during the tick.
5. `inconsistent-state-tolerance` — no global invariant checks; world may be inconsistent outside the critical path.

Out of scope: full Noita-scale world generation (handled by `world-streaming`), save/restore of streamed chunks, incremental snapshots beyond `dirtyChunks` (already merged).

## Acceptance

- [ ] Parent is delivered only after all five sub-goals land on `main`.
- [ ] `goalq.py validate` passes on the merged tree.
- [ ] `group:` field set on the parent so `goalq.py` recognizes the subfolder structure.

## Result

Written at delivery: merge summary and unverified dimensions.
---
id: demand-driven-chunk-streaming
title: Demand-driven chunk streaming
status: planning
priority: 40
track: perf
depends: [host-sim-thread-infra, dirty-chunk-tracking]
blocked-by: []
areas: [world, streaming, sim-engine]
---

## Why
PO direction: *"World can be inconsistent. Prioritize close chunks, update fat chunks only on demand. Parallelize calculations."* Current `world-streaming` assumes consistent simulation. This implements explicit demand-driven policy: viewport chunks at full rate, nearby at reduced rate, distant frozen until needed. Unlocks Noita-scale vertical descent.

## Scope
- `ChunkPriority` (critical/high/low/frozen) driven by `ViewportTracker`
- `SimulationWorker` tick loop processes priority bands in parallel
- `ChunkRegion` loads/stores on demand
- Inconsistent-state tolerance (no global invariant checks)
- Deterministic replay still works for critical path

## Acceptance
- [ ] 1024×1024 world runs at 60Hz tick on dev Mac (Release) with <8ms p95
- [ ] Viewport (320×180) + 1-chunk margin = critical priority, full simulation
- [ ] Chunks 2-4 away = high priority, 30Hz effective
- [ ] Chunks 5+ away = low priority, 10Hz or frozen until player approaches
- [ ] Deterministic replay of critical-path chunks matches full-sim baseline
- [ ] No global consistency assertion fails in tests
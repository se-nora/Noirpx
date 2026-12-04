---
id: parallel-priority-bands
title: Parallel processing of priority bands
status: todo
priority: 20
complexity: 9
track: perf
depends: [priority-banded-simulation]
blocked-by: []
areas: [sim-engine]
---

## Why

PO direction: *"Parallelize calculations."* After `priority-banded-simulation` gates chunks by band, each band can be processed independently (no cross-band dependencies during the tick). Parallel band processing cuts wall-clock tick time on multi-core devices.

## Scope

- `Simulation.advance` splits the due chunks into bands and processes critical, then high, then low bands in parallel (e.g., via `DispatchQueue.concurrentPerform` or `TaskGroup`).
- Band order preserved: critical completes before high starts; high before low. This maintains deterministic ordering for dependencies (e.g., explosions from critical chunks affecting high chunks next tick).
- Chunk-local state (cells, thermal) remains thread-confined; no shared mutable state across chunks.
- Reproducibility: parallel execution produces bit-identical results to serial for the same seed and inputs.
- Unit tests: parallel vs serial digest equivalence, TSan clean, benchmark on dev Mac.

Out of scope: chunk loading (see `on-demand-chunk-loading`), inconsistent-state tolerance (see `inconsistent-state-tolerance`).

## Acceptance

- [ ] Bands processed in parallel with preserved inter-band order.
- [ ] Parallel tick digest matches serial baseline for all benchmark scenes and seeds.
- [ ] No TSan warnings in functional tests.
- [ ] `goalq.py validate` passes.
- [ ] MARKETING_VERSION minor bump (app sources touched: Simulation.swift).

## Result

Written at delivery: merge summary and unverified dimensions.
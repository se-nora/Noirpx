---
id: render-frame-contract-unblock
title: Render frame contract (unblocked)
status: planning
priority: 48
track: infra
depends: [host-sim-thread-infra, simulation-worker-input]
blocked-by: []
areas: [rendering]
---

## Why
`render-frame-contract` in Todo blocked 3 passes. Entire rendering pipeline (dirty rects, incremental snapshots, GPU particles) depends on a stable frame contract. This codifies current double-buffer + viewport write as the contract with tests.

## Scope
- Define `RenderFrame` contract: `SnapshotBundle` → `RenderCommands` → `MetalEncoder`
- Explicit ownership, lifetime, synchronization in `INTERFACES.md`
- `RenderFrameContractTests`: no main-thread mutation of sim state, GPU completion before snapshot recycle
- Current `MetalRenderer` + `GameModel` conform without behavior change

## Acceptance
- [ ] Contract document (`INTERFACES.md` section) signed off by architect
- [ ] `RenderFrameContractTests` pass: no sim mutation from render, snapshot recycle after GPU fence
- [ ] Current `MetalRenderer` + `GameModel` conform without behavior change
- [ ] Unblocks `dirty-chunk-tracking`, `renderer-incremental-merge`, `gpu-particle-system`
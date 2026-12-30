---
id: sim-scratch-buffers
title: Reusable MaterialAction scratch per pass owner
status: todo
priority: 40
complexity: 8
runner: claude
epic: performance
depends: [sim-allocation-meter]
blocked-by: []
areas: [sim-engine, sim-rules]
refinement-costs: 0.64
refinement-costs-general-purpose: 0.63
refinement-costs-manager: 0.01
---

## Why
Every acting cell builds a `MaterialAction` by value (`Sources/SimulationCore/Materials/MaterialAction.swift`): a struct holding six arrays (`writes`, `moved`, `thermalTransfers`, `thermalWrites`, `motionWrites`, `explosions`). Each non-empty array is a heap allocation, made and freed once per cell per tick, on the scan path and inside every phased worker. Allocation in the hot loop is the main obstacle to the PLAN.md tick budget on iPhone and makes phased workers contend on the allocator. One reusable action per pass owner removes it.

## Scope
- `MaterialAction` becomes a reusable scratch value: a `reset()` that clears every array with `removeAll(keepingCapacity: true)` and clears `verticalMove`.
- The material behaviors (`Sources/SimulationCore/Materials/*Behavior.swift`, `MaterialBehavior.swift`, `MaterialVelocityResolver.swift`) fill an `inout MaterialAction` supplied by the caller instead of returning a new one.
- One scratch per pass owner: one on `Simulation` for the scan loop (`Simulation.swift`, the apply block around `:948-1063`), one per `PhasedWorker` (`PhasedWorker.swift:254`, `apply(_:)` at `:344`). A scratch is never shared between workers.
- `ResidentSimulation.swift` (around `:129`) calls the same behavior API, so it is updated in the same change; no legacy by-value overload stays behind.
- The scan loop stops building the per-tick `chunksByY` dictionary (`Simulation.swift:876-883`): `activeChunksList` is sorted by (chunkY, chunkX) (`:809`), so the loop iterates runs of equal chunkY and keeps the same row-band order.
- Order of writes, random draws and results is unchanged; this is a storage change only.

Non-goals: the per-cell thermal `Dictionary` (`sim-thermal-transfers-inline`), destination arrays inside the behaviors (`sim-destinations-in-scratch`), the explosion queue (`sim-explosion-queue-ring`), unsafe pointers for cell storage, any rule change.

## Acceptance
- [ ] `grep -rn "MaterialAction(" Sources/SimulationCore` shows construction only at the scratch owners (`Simulation`, `PhasedWorker`, `ResidentSimulation`), none in `Sources/SimulationCore/Materials/`, and no behavior method returns `MaterialAction`.
- [ ] `grep -n "chunksByY" Sources/SimulationCore/Session/Simulation.swift` prints nothing.
- [ ] The allocation meter from `sim-allocation-meter` is run before and after on every scene and schedule it reports; allocations per tick drop on every scene with liquid or thermal activity and rise on none. Both tables go into the Result.
- [ ] `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no golden digest re-recorded; `SimBenchmark --digest` matches `main`.
- [ ] `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local Release numbers, both recorded in the Result; local numbers are not iPhone evidence).
- [ ] No showcase scenario: pure performance change with identical output.

## Result

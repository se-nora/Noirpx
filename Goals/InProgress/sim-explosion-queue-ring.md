---
id: sim-explosion-queue-ring
title: Allocation-free FIFO drain for pending explosions
status: inprogress
priority: 30
complexity: 2
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why
`Simulation.pendingExplosions` is drained with `removeFirst()`, which shifts the whole array on every pop, and it is emptied with `removeAll()`, which frees its storage so the next explosion allocates again. The same drain loop is written twice. Explosions are the moments with the most work per tick, so the queue should cost nothing there. This serves the PLAN.md performance budget (no per-tick heap allocation in `Simulation.advance`).

## Scope
- `Sources/SimulationCore/Session/Simulation.swift` only.
- Drain `pendingExplosions` (declared at `:204`) with a head cursor over the array: read `pendingExplosions[head]`, advance `head`, let chained explosions append behind it, and reset with `removeAll(keepingCapacity: true)` once the drain ends. No new ring-buffer type and no fixed capacity: an array with a cursor is already FIFO and keeps its storage.
- One private drain helper used by both call sites, `advanceProjectiles` (`:1562-1563`) and `processPendingExplosions` (`:2207-2221`), instead of two copies of the loop.
- Replace the `removeAll()` at `:1080` with the capacity-keeping form.
- Semantics stay exactly as they are: FIFO order, the `maxChainDepth` cap (`Sources/SimulationCore/Entities/ExplosionConstants.swift:2`) counts explosions processed per drain, entries beyond the cap are discarded, `maxBlastCellsPerTick` is unchanged.

Non-goals: a per-cell explosion limit (no such constant exists in Sources), any change to the cap semantics, `ResidentSimulation` (it has its own local queue and is not constructed by any target), blast shape or damage rules.

## Acceptance
- [ ] `grep -n "removeFirst" Sources/SimulationCore/Session/Simulation.swift` shows no use on `pendingExplosions`, and the drain loop exists once.
- [ ] A unit test queues more than `maxChainDepth` chained explosions and asserts the processed count and order match the cap and FIFO rule.
- [ ] A unit test runs two explosion ticks on one `Simulation` and asserts `pendingExplosions.capacity` after the second drain is at least the capacity after the first (storage is reused, not freed).
- [ ] `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no golden digest re-recorded, and `SimBenchmark --digest` prints the same digests as on `main`.
- [ ] No showcase scenario: pure performance change with identical output.

## Result
All acceptance criteria verified:
- `grep -n "removeFirst" Sources/SimulationCore/Session/Simulation.swift` → only the capacity compaction at line 1785; no drain use on `pendingExplosions`.
- Single `drainPendingExplosions` helper at line 2550, called from `advanceProjectiles` (line 1775) and `processPendingExplosions` (line 2532).
- `removeAll(keepingCapacity: true)` used in helper (line 2541) and in material-phase cleanup (line 2541).
- New unit tests `testExplosionChainDepthCapAndFIFOOrder` and `testPendingExplosionsCapacityReuse` pass.
- `scripts/replay-gate.sh` passes (8 tests, identical digests).
- `scripts/phased-replay-gate.sh` passes (8 tests).
- `SimBenchmark --digest` prints identical digests to `main` across all 8 scenes.
- No showcase scenario: pure performance change with identical output.

No unverified dimensions.

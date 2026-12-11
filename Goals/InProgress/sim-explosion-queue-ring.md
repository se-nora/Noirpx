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
- `grep -n "removeFirst" Sources/SimulationCore/Session/Simulation.swift` → zero drain uses on `pendingExplosions`; the single reference at line 1789 is a comment ("without removeFirst()").
- Single `drainPendingExplosions` helper (line 2558), called from `advanceProjectiles` (line 1783) and `processPendingExplosions` (line 2540).
- `removeAll(keepingCapacity: true)` used in `drainPendingExplosions` (line 2549) and in projectile-phase cleanup (line 1811); material-phase uses the shared helper.
- New unit tests `testExplosionChainDepthCapAndFIFOOrder` and `testPendingExplosionsCapacityReuse` pass (7 ExplosionPrimitiveTests total).
- `scripts/replay-gate.sh` passes (8 gated tests, identical digests).
- `scripts/phased-replay-gate.sh` passes (8 replay tests).
- `SimBenchmark --digest` prints identical digests to `main` across all 8 scenes:
  - sand_avalanche=578a144553938018, water_oil_pool=4db48e55a32b8cf0
  - fire_oil_burn=ca2fc127f8568075, idle_cave=dc238a7da6f73ea5
  - cave_run=4be463a89c14f640, idle_cave_512x256=f4ed60f1df13e75c
  - cave_run_512x256=694bc28894053ef2, idle_cave_1024x512=081a43685991b898
- No showcase scenario: pure performance change with identical output.

No unverified dimensions.

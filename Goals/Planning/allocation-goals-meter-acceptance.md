---
id: allocation-goals-meter-acceptance
title: Rewrite the allocation goals' acceptance against the allocation meter
status: planning
priority: 40
complexity: 2
track: perf
depends: [sim-allocation-meter]
blocked-by: []
areas: [perf]
runner: claude
---

## Why

`sim-thermal-transfers-inline`, `sim-destinations-in-scratch` and
`sim-allocation-free-tick` ask for "P95 <= 3.5 us (baseline 2.7 us)" and
Instruments runs; the measured `cave_run` P95 is about 500 us, so the bar cannot
be met. `bench-cave-run-1024-outcome` does not yet say that fixing its scene
also ends the exemption in `SimBenchmark --allocations`. The product owner
accepted `sim-allocation-meter` with the replacement text below. That pass may
not edit other goals' files, so a planning pass applies it.

## Scope

- Replace only the `## Acceptance` block of the three allocation goals (keep
  front matter, status, location and any `## Result`).
- Add the lines below to `bench-cave-run-1024-outcome`.
- Align `sim-explosion-queue-ring` ("allocation-free" with no meter check) the
  same way.
- Out of scope: source changes.

## Acceptance

- Each file listed here carries the text below, or the Result says why it
  differs.

Comparisons use the 24 measured rows of PLAN.md's allocation baseline; phased-4
rows count only within their recorded spread.

`sim-thermal-transfers-inline`:

- No `Dictionary` is built per cell from `thermalTransfers` anywhere in
  `Sources/SimulationCore`; the Result shows the grep and its empty output.
- `SimBenchmark --allocations` (Release) is run before and after on every scene
  and schedule it measures; both tables go into the Result. Allocations per tick
  drop on every scene with thermal transfers (the Result names them) on the scan
  and phased-1 lines, and rise on no scan or phased-1 line; phased-4 lines move
  by no more than the spread recorded in PLAN.md's allocation baseline.
- All thermal behavior tests pass (fire, water and steam; lava and water; chain
  limits).
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no
  golden digest re-recorded; `SimBenchmark --digest` matches `main`.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, both recorded in the Result; not iPhone evidence).
- No showcase scenario: pure performance change with identical output.

`sim-destinations-in-scratch`:

- No `MaterialBehavior` destination method returns `[CellPosition]`; the Result
  shows the grep over `Sources/SimulationCore/Materials` and its empty output.
- All behavior-level tests pass.
- `SimBenchmark --allocations` (Release) is run before and after on every scene
  and schedule it measures; both tables go into the Result. Allocations per tick
  drop on sand_avalanche, water_oil_pool and fire_oil_burn on the scan and
  phased-1 lines, and rise on no scan or phased-1 line; phased-4 lines move by
  no more than the spread recorded in PLAN.md's allocation baseline.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no
  golden digest re-recorded; `SimBenchmark --digest` matches `main`.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, both recorded in the Result; not iPhone evidence).
- No showcase scenario: pure performance change with identical output.

`sim-allocation-free-tick`:

- `SimBenchmark --allocations` (Release) prints `ALLOCS_PER_TICK_MAX=0` on the
  scan and phased-1 lines of sand_avalanche, water_oil_pool and fire_oil_burn.
  Phased-4 lines stay within the worker-dispatch excess recorded in PLAN.md's
  allocation baseline, or the Result shows it removed. The cave rows are
  recorded before and after, and every remaining cave allocation is named with
  its source (the cave ticks include `CaveRun` game logic).
- A test drives `Simulation.advance` directly (no SimBenchmark scene code inside
  the counted window), counts with the allocation meter, and asserts zero
  allocations across 600 seeded ticks of the three dense scenes under scan and
  phased 1; it runs in `scripts/checks.sh`.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no
  golden digest re-recorded; `SimBenchmark --digest` matches `main`.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, both recorded in the Result; not iPhone evidence).

`bench-cave-run-1024-outcome` (add `sim-allocation-meter` to `depends`; the
scene also leaves `.playing` at tick 261 under scan, phased 1 and phased 4 on
8501a59f):

- The scene stays `.playing` under scan, phased 1 and phased 4.
- The `--allocations` exempt set and its line handling are removed, so any scene
  leaving `.playing` exits 1; `--allocations` prints 27 measured lines with
  `TICKS=540`.
- The 3 unavailable rows in PLAN.md's allocation baseline are replaced by
  measured values with their own commit and date, and the unavailable text in
  README is removed.
- `--digest` prints 9 `DIGEST=` lines; the other 8 are unchanged.

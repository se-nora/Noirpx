---
id: phase-change-verify
title: Benchmark, manual verification, and performance guard for phase change
status: todo
priority: 48
complexity: 4
epic: materials
depends: [phase-change-contracts, boss-arena-daily-seeds]
blocked-by: []
areas: [sim-rules, perf]
runner: claude
group: gas-liquid-phase-change
---

## Why

Expansion adds neighbor scans and writes per phase change. Must verify it stays within the 8 ms p95 tick budget and behaves correctly in the running app.

## Scope

**1. Benchmark (automated):**
- Add `PhaseChangeBenchmark` to `Tests/SimulationCoreTests/SimBenchmarkTests.swift` (or new file):
  - Scene: 1000 water cells at boil threshold, surrounded by empty space
  - Measure tick time over 100 ticks (p50, p95, p99)
  - Assert p95 ≤ 8 ms (current cave_run P95 = 2.7 µs — headroom is large)
  - Run in release config: `swift test -c release --filter PhaseChangeBenchmark`

**2. Manual verification (macOS app):**
- Build and launch macOS app (`Noirpx.app`)
- Paint water pool (≈50 cells), place lava underneath
- Observe: water boils → ≥2 steam cells appear instantly per water cell (expansion visible)
- Steam rises, spreads along ceiling, condenses back to water droplets
- No solids destroyed, no visual glitches
- Close app, verify clean exit

**3. Performance guard:**
- In `Simulation.advance`, add debug assertion (debug config only):
  ```swift
  #if DEBUG
  assert(phaseChangeEventsThisTick <= 64, "Phase change cap exceeded: \(phaseChangeEventsThisTick)")
  #endif
  ```
- Ensures cap is never silently exceeded in development

**4. Determinism stress test:**
- Run `CaveRunTests.testDeterministicReplay` on the five daily seeds (`DailyWorld.seeds`), 500 ticks each
- Two runs of the same seed must give the same digests
- Run in parallel: `swift test --parallel --filter testDeterministicReplay`

## Acceptance

- PhaseChangeBenchmark p95 ≤ 8 ms in release
- Manual verification: boiling water visibly expands to steam (Noita-like)
- CaveRun deterministic replay green on the five daily seeds × 500 ticks
- No test > 3 s (full default tier ≤ 60 s)
- Debug assertion catches cap exceedance (testable by forcing 100 simultaneous boils)

## Evidence Required

- `swift test -c release --filter PhaseChangeBenchmark` output showing p95 ≤ 8 ms
- Screenshot or description of manual verification (boiling water → steam expansion)
- `swift test --parallel --filter CaveRunTests` green
- `swift test --parallel` full default tier green, wall time ≤ 60 s, max test ≤ 3 s
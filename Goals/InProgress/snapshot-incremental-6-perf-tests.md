---
id: snapshot-incremental-6-perf-tests
title: Incremental snapshot performance regression harness
status: inprogress
priority: 15
complexity: 7
track: infra
depends: [snapshot-incremental-3-incremental-snapshot, snapshot-incremental-4-bundle-publication, snapshot-incremental-5-renderer-atlas]
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

The incremental optimization must be guarded against regressions. Need automated tests that measure dirty-chunk ratio in representative scenes, publish latency, renderer draw time, and digest invariance, with hard thresholds that fail the build if violated.

## Scope

**Files created:**
- `Tests/SimulationCoreTests/IncrementalSnapshotTests.swift` (new)
  - `testDirtyChunkRatioCaveRun`: Run `cave_run` benchmark scene (600 ticks, fixed seed); measure `dirtyChunks.count / totalChunks` per tick; assert P95 ≤ 5% over 1000 ticks
  - `testDirtyChunkRatioSandAvalanche`: Same for `sand_avalanche` scene
  - `testPublishTimeP95`: Use `SimBenchmark` harness to measure worker-thread `SnapshotBundle` construction time (excluding rasterization); assert P95 ≤ 2ms on M3 Release
  - `testRendererDrawTimeP95`: Measure `MetalRenderer.draw()` time in `cave_run` scene; assert P95 ≤ 2ms (dirty uploads only)
  - `testDigestInvariance`: Verify `SimulationSnapshot.digest` equals full-copy baseline for identical world state (parameterized over multiple seeds)

- `Tests/SimBenchmark/IncrementalSnapshotBenchmark.swift` (new, or extend existing `SimBenchmark`)
  - Add `incrementalSnapshot` measurement to `SimBenchmark` scenes
  - Output JSON with `dirtyChunkRatioP50`, `dirtyChunkRatioP95`, `publishTimeP50`, `publishTimeP95`, `rendererDrawTimeP50`, `rendererDrawTimeP95`, `digestMatch`

- `Sources/SimulationCore/Session/Simulation.swift`
  - Expose `var dirtyChunkCount: Int { dirtyChunks.count }` for test access (internal)

**Test execution:**
- Run in default tier: `swift test --parallel -c release --filter IncrementalSnapshotTests`
- Must complete in <3s per test (default tier budget)
- Slow tier (`NOIRPX_SLOW_TESTS=1`): 1000-tick measurements with multiple seeds

**Thresholds (from parent goal acceptance):**
- Dirty-chunk ratio P95 ≤ 5% in `cave_run` and `sand_avalanche`
- Publish P95 ≤ 2ms (M3 Mac, Release, worker-thread only)
- Renderer draw P95 ≤ 2ms (M3 Mac, Release, `cave_run` scene)
- Digest invariance: 100% match vs. full-copy baseline

## Acceptance

- `IncrementalSnapshotTests` passes in default tier (<3s each)
- Dirty-chunk ratio P95 ≤ 5% in both benchmark scenes (1000 ticks, fixed seed)
- Publish P95 ≤ 2ms on M3 Release (documented in test output)
- Renderer draw P95 ≤ 2ms on M3 Release (`cave_run` scene)
- `testDigestInvariance` passes — incremental publish produces identical digest
- `SimBenchmark` output includes incremental metrics
- No flaky tests (deterministic seeds, no timing-dependent assertions)
- Full test suite `swift test --parallel -c release` passes
- `PLAN.md` updated to note incremental snapshot is live
- `sim-parallel-chunks`, `world-streaming`, `world-continuous-descent` goal files updated to remove `blocked-by: [snapshot-incremental]` (separate PRs)

## Result

The incremental-snapshot regression harness is merged. The PO's rulings replaced the acceptance above (see the PO ruling notes in the pass state).

- **Default tier.** `IncrementalSnapshotTests` gates dirty-tracking precision (spurious dirty chunks ≤ 10%) and digest invariance on cave_run seed 42, a reduced sand_avalanche (128 rows, 100 ticks) and the digest workload (5 seeds × 60 ticks). It also has a negative control and fail-closed runner tests. Every test runs in under 3 s.
- **Slow tier.** Full 1000-tick sand_avalanche on seeds 1001, 42, 123 and 999, with the spurious-dirty gate on a 20% baseline ratchet (measured 14.0–15.8%). cave_run on seeds 42 and 123 (spurious 0% and 9.0%). All digests matched 1000/1000.
- **Dirty/active ratio tripwire.** 0.05 for cave_run, where it can't trip (P95 0.035). sand_avalanche can trip it and measures P95 0.108, so it holds a 0.15 ratchet: the 5% target is not met there.
- **`SimBenchmark --incremental`.** An exclusive flag with unit-tested CLI parsing. It prints JSON Lines with the 7 goal metrics plus the precision and dirty/live metrics. Publish and draw times are labeled proxies, and no test asserts on wall-clock time.
- **Docs.** PLAN.md (M3 bullet, Baselines, Open decisions) and README are updated.
- **QA.** ACCEPT WITH LIMITS. PO: ACCEPT.

Unverified:
- The real MetalRenderer.draw and SnapshotBundle publish against their ≤ 2 ms budgets. Only CPU proxies were measured, local M3 Release: publish P95 70 µs (sand) and 19 µs (cave), cave draw-proxy P95 448 µs.
- Performance on a device.
- A genuine full-copy baseline for cave_run.
- The dirty ratio on a large world.
- A live `--incremental` process, and byte-identity of the default and `--digest` output: no agent can run the binary.
- The full sand gates run only with NOIRPX_SLOW_TESTS=1.
- `checks.sh --quick` fails only on HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes, measured at 52–73 s against a 45 s limit on a loaded machine. It was already flaky on main; see fire-oil-watchdog-baseline.
- The blocked-by cleanup in sim-parallel-chunks, world-streaming and world-continuous-descent is left to separate PRs.

Follow-ups:
- snapshot-dirty-precision (required)
- snapshot-incremental-large-world-gate
- snapshot-incremental-apple-host-timing
- docs-snapshots-digest-incremental
- benchmark-cave-run-script-seed-survival
- benchmark-sand-avalanche-cost
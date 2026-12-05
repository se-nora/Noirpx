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
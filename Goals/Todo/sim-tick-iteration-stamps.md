---
id: sim-tick-iteration-stamps
title: Deterministic row-major tick iteration with per-chunk stamps instead of sets
status: todo
priority: 8
track: perf
depends: [sim-chunk-storage-array]
blocked-by: []
areas: [sim-engine]
group: frame-budget
# Previously incorrectly marked as merged (version 0.91.3).
# Worktree and branch exist but were never actually merged to main.
# The branch has a "fake merge commit" (404f972 "sim-tick-iteration-stamps: merge agent/sim-tick-iteration-stamps into main")
# but no real merge commit on main. The goal was incorrectly marked done.
# Worktree: /Users/nora/Noirpx-worktrees/sim-tick-iteration-stamps
# Branch: agent/sim-tick-iteration-stamps
# Last commit: 404f972 (ahead of main by N commits)
# Working tree: clean
# Action needed: Rebase branch onto current main, verify work, then run merge-goal.sh
---

## Why

Even after `sim-chunk-storage-array` removes per-cell dictionary hashing, the tick still builds a fresh `[CellPosition]` of every occupied cell in the active region, sorts it by y then x (O(n log n)), guards writes with `moved: Set<CellPosition>` (hashing per cell), and tracks `touchedChunksThisTick: Set<ChunkPosition>` (hashing per chunk). These allocations and hashes run every tick and scale with the number of occupied cells, not with what actually changed.

This goal replaces those per-tick set-based structures with array-backed, tick-stamped storage: row-major iteration over the chunk array instead of collect+sort, per-chunk `stamp: [UInt16]` for moved cells instead of a global hash set, and per-chunk touched flags instead of a set. Digests must not change — the settle order and RNG draw order stay exactly the same.

## Scope

Core tick-loop change in `Sources/SimulationCore/Session/Simulation.swift`, building on `sim-chunk-storage-array`'s array-backed storage:

- Build the per-tick position stream by iterating chunks in **chunk-row-band-major order** — outer loop over chunk rows (`chunkY`), then local cell row within that row band (`localY`), then chunks within the band (`chunkX`), then local cell column (`localX`) — which reproduces the exact global (y, then x) settle order of the current collect+sort. Only occupied cells enter the stream.
- Replace `moved: Set<CellPosition>` with per-chunk `movedStamp: [UInt64]` inside `SimulationChunk`, keyed by the current tick index: `contains(pos)` = `stamp[cellIndex] == currentTick`, insert = `stamp[cellIndex] = currentTick`. A small `MovedTracker` type wraps `contains(_:)`, `insert(_:)`, and `formUnion(_:)` and replaces the `Set<CellPosition>` parameter threaded through `MaterialBehavior.resolve` (~17 files under Materials/ and Entities/) and `ProjectileEntity.advanceDigging`. Newly created cells are not stamped until they move, preserving the "no cell advances twice per tick" invariant and the no-mutation-during-iteration rule.
- Keep dirty rect logic unchanged: sleeping chunks still skip RNG draws, dirty rects still expand one cell at edges, neighbor chunks still wake across edges.
- Preserve snapshot chunk order (sorted y-then-x) and all other snapshot/digest behaviour.
- Keep the change independent of threading. Do not touch `AppleHost`, and do not change material rules.

## Acceptance

- Every replay, digest, dirty-rect, liquid/thermal, and command test passes unchanged; serial and restored worlds produce byte-identical snapshots for the same seed and input.
- `SimBenchmark` at 1024×512: p50 tick at least 2× faster on `idle_cave` and `cave_run` scenes compared to the `sim-chunk-storage-array` baseline; dense scenes (`water_oil_pool`, `fire_oil_burn`) not slower; before/after numbers in `## Result`.
- A post-change `sample` of the tick shows hashing/dictionary leaves below 10% of main-thread samples.
- Peak memory stays within 10% of the `sim-chunk-storage-array` baseline (per-chunk stamp arrays allocated lazily only for active chunks).
- macOS Release build and launch verified; no `MARKETING_VERSION` change in the branch.

## Result

Previously marked as merged but never actually merged to main. Worktree and branch exist at /Users/nora/Noirpx-worktrees/sim-tick-iteration-stamps with branch agent/sim-tick-iteration-stamps. Needs rebase and proper merge via merge-goal.sh.
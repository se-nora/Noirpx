---
id: snapshot-allocation-churn
title: Stop per-tick chunk array reallocation behind the 84 GB footprint
status: inprogress
priority: 1
complexity: 7
track: perf
depends: []
blocked-by: []
areas: [sim-engine, app-host]
runner: claude
---

## Why

A release build of the game (`world-streaming-parallel-generation`, pid 9579 on
2026-12-13) reached an 84 GB physical footprint (peak 90.7 GB) after 7 minutes
of play, while its live heap was only about 110 MB (`heap`: 280k nodes). `vmmap
--summary` put the footprint in 49,125 empty small-zone malloc regions (191 GB
virtual, 82.6 GB counted as swapped); RSS swung between 4.9 GB and 410 MB. Freed
memory is piling up faster than the system reclaims it, which makes the game
look like it uses absurd memory, risks jetsam and memory pressure on smaller
Macs, and wastes CPU in the allocator.

The churn source, from a 3 s `sample`: `Simulation.snapshot` builds a
`ChunkSnapshot` per dirty chunk that shares (copy-on-write) the live chunk's
`cells`, `thermalStates`, `velocityYQ8` and `travelRemainderQ8` arrays
(`Sources/SimulationCore/Session/Simulation.swift`, the `all[pos] =
ChunkSnapshot(` and `dirtySnapshots.append(ChunkSnapshot(` sites). On the next
tick the phased workers write those arrays while the snapshot still holds
them, so every dirty chunk's arrays are copied in full
(`_consumeAndCreateNew`) and the old buffers freed when the snapshot bundle is
dropped (`destroy for SnapshotBundle / ChunkSnapshot`, `COWArray.Buffer`
deinit). That is several 20-48 KB allocations per dirty chunk per tick,
allocated on worker threads and freed on another thread, which matches the
heap's size classes (`ThermalCellState` 48 KB, `Int32` 20 KB, `Material`).
The same pattern exists on `main`.

## Scope

1. Diagnose before fixing: confirm the per-tick allocation volume with a
   reproducible measurement (allocation count and bytes per tick for the
   snapshot path, for example an allocation-counting test or `xctrace`
   Allocations on a headless run), on a cave run and a streamed run.
2. Remove the per-tick allocate-copy-free cycle for chunk arrays: the live
   chunk must not lose buffer uniqueness every tick because a snapshot is
   alive. Compare at least three designs in the spec (for example a reusable
   per-chunk snapshot buffer pair copied into in place, dirty-row copies into
   pooled buffers, or releasing the previous snapshot before the next
   simulation write) and pick against AGENTS.md principles. Keep snapshot
   contents, ordering and digest byte-identical.
3. Secondary churn in the same frame loop:
   - `TickCommandQueue.drain(upToTick:)`
     (`Sources/GamePresentation/TickCommandQueue.swift`) allocates two arrays
     every pump even when the queue is empty; return early when nothing is due.
   - `GameModel.scanAndDiscover(bundle:)` (`AppleHost/GameModel.swift`)
     iterates every cell of every visible chunk into a `Set` per frame; scan
     only dirty chunks or skip once everything is discovered.
4. Add a footprint regression guard: a test or script that runs N ticks of a
   streamed and a cave run headless and fails if allocation bytes per tick in
   steady state exceed a stated budget.

Out of scope: chunk streaming residency policy, generation worker scheduling,
renderer memory, changes to snapshot semantics.

## Acceptance

- Before/after numbers in `## Result`: allocations and bytes per tick on the
  snapshot path, and the game's `footprint` after 7 minutes of play in a
  release build (before: 84 GB footprint, 110 MB live heap).
- Steady-state chunk array allocations per tick drop by at least 90% for
  dirty chunks; physical footprint after 7 minutes stays under 2 GB.
- Snapshot digests and every existing determinism and golden test are
  unchanged.
- Tick time does not regress (measure per the no-timing-under-full-load rule:
  CPU idle before timing).
- `TickCommandQueue.drain` allocates nothing when no command is due (test).
- The regression guard from scope item 4 runs in `scripts/checks.sh
  <worktree> --full` and fails on the pre-fix code.
- `scripts/checks.sh <worktree> --full` passes.

## Result

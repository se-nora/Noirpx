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

`COWArray` recycles up to two spare buffers per array; snapshots hold a
one-reference view (`COWArray.ReadOnly`). Spares are released when a chunk
sleeps (one still writable by the phased step keeps them until the first tick it
is not), is deallocated or is evicted. The tick command queue no longer
allocates when nothing is due. `SimBenchmark --snapshot-churn` guards this in
`checks.sh --full` and fails on the unfixed code. The guard baseline is the
pre-fix commit `bbb49d84`.

| Guard, unfixed -> fixed | Allocations / dirty chunk | Bytes / dirty chunk |
| --- | --- | --- |
| cave, app (budgeted) | 4.087 -> 0 | 79,653 -> 0 |
| cave, stress | 4.087 -> 0.511 | 79,653 -> 9,957 |
| streamed, app (budgeted) | 20.000 -> 0 | 389,760 -> 0 |
| streamed, stress | 20.000 -> 2.500 | 389,760 -> 48,720 |

| Per tick, unfixed -> fixed | Dirty chunks | Array allocations | Array bytes | Total bytes |
| --- | --- | --- | --- | --- |
| cave, app | 7.83 | 32 -> 0 | 623,616 -> 0 | 761,764 -> 137,313 |
| cave, stress | 7.83 | 32 -> 4 | 623,616 -> 77,952 | 761,750 -> 215,502 |
| streamed, app | 2.00 | 40 -> 0 | 779,520 -> 0 | 922,307 -> 141,862 |
| streamed, stress | 2.00 | 40 -> 5 | 779,520 -> 97,440 | 922,257 -> 239,421 |

`app` drops 100%; `stress` drops 87.5% in both scenes, below the 90% criterion.
The app is not instrumented: counts come from `SimBenchmark`'s model of its
snapshot retention. `stress` additionally models pending main-thread publish
tasks, which the existing goal `published-bundle-task-retention` removes.

Tick time: unverified (no idle CPU window). Median incl. publish, fixed vs
current `main`, under load:

- Run A (load 29-31): streamed app 103.3%, cave app 94.8%, streamed stress
  110.9% (102.3% vs unfixed code in the same tree).
- Run B (load not recorded, 5 alternations): cave app 96.1%, cave stress
  91.8%, streamed app 102.2%, streamed stress 104.2%.
- A first version was at 120% on streamed because every `COWArray` grew from
  one reference to three; the `ReadOnly` view removed that.

Criterion "physical footprint after 7 minutes stays under 2 GB": Not measured
(tools denied). Waived at PO acceptance and deferred to
`memory-footprint-probe`. Whether the 84 GB symptom is fixed is unproven.
`footprint`, `vmmap`, `heap` and `/usr/bin/time` are all denied by permissions
in the unattended run; RSS is not a substitute. The fix's effect on the
reported footprint is shown only by the allocation counts of the benchmark's
model of the app.

Resident set size only (`ps`, headless Release app, 7 minutes of play, start ->
minute 7, MB = KB/1024, samples transcribed by hand from `ps`): cave unfixed
340 -> 283, fixed 341 -> 275; streamed unfixed 193 -> 135, fixed 190 -> 163
(about 28 MB above unfixed). The unfixed build's RSS was under 400 MB at the
start and at minute 7, the only two points sampled. RSS excludes swapped and
compressed memory, so this does not show whether the footprint growth
reproduced. Water was poured in `cave-run`; the streamed picker has no water
entry, so the default material was used, with different seeds per run.

Known limit: a chunk alternating between sleep and wake releases and
reallocates its spares. No showcase scenario: performance only, no visible
behaviour. Unverified: idle-machine timing, physical footprint and peak,
footprint of a human-played 7-minute windowed session, play feel and frame
pacing, real-window app session, iOS, physical devices. `checks.sh --full` runs
at delivery.

`GameModel.scanAndDiscover` has no code change: it already returns once
everything is discovered (`AppleHost/GameModel.swift:1850`). A dirty-only scan
could miss unchanged chunks entering view; `discovery-scan-cost` measures the
cost first. Snapshot digests are unchanged: `SnapshotDigestPinTests` holds
literals captured on the unfixed code, and they pass.

Follow-ups: `memory-footprint-probe` (footprint), `publish-path-allocations`
(remaining publish-path bytes, idle-CPU tick time), `discovery-scan-cost`
(discovery scan).

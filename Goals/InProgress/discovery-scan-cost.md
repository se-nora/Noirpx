---
id: discovery-scan-cost
title: Measure and cut the per-frame material discovery scan
status: inprogress
priority: 40
complexity: 4
epic: performance
depends: []
blocked-by: []
areas: [app-host, game-presentation]
runner: claude
refinement-costs: 5.05
refinement-costs-architect: 1.99
refinement-costs-manager: 3.06
---

## Why

A frame must stay cheap while the player is still finding materials (PLAN.md,
"Scale and performance"). Until every drawable material is discovered,
`GameModel.scanAndDiscover(bundle:)` (`AppleHost/GameModel.swift`) reads
snapshot cells on the main thread in every drawn frame:

- A cave run (`residentChunks == nil`, Sanctuary too) covers every live chunk
  in the world, not only the visible ones: up to 16x8 chunks, 524,288 cells.
- A streamed run covers the chunks of the view around the camera focus: up to 64
  chunks at the 427-cell view.
- It does not ask whether this snapshot tick was already scanned. Frames can
  outnumber publishes (fps setting up to 240).
- It builds sets and arrays on every scan, and `fullChunks` sorts all chunk
  keys before the region filter.

No measurement isolates this cost. A player who never meets one material pays
it for the whole session. A full-world form of this scan once took 16% of
main-thread samples (`Goals/Merged/0.81.0.host-discovery-scan-fix.md`).

## Scope

- Move the scan out of the host into a pure type in
  `Sources/GamePresentation`, with no state that depends on having seen every
  snapshot. `GameModel` calls it and calls `MaterialDiscovery.observe` only
  when it found something.
- Starting design: a material bit mask (`Material` has fewer than 32 cases),
  early exit once everything still undiscovered is found, chunks of a region
  looked up by position, and never `fullChunks`.
- Only if the new median is still over 0.2 ms: skip a chunk whose cell buffer
  the previous scan already read while it was inside that scan's region. This
  may need a small public accessor in `Sources/SimulationCore`
  (`ChunkSnapshot`). The scanner keeps no snapshot older than the one the host
  already holds, so live chunks are not forced to copy their buffers.
- Add an exclusive `SimBenchmark --discovery-scan` mode that runs the previous
  and new scan alternately on the same snapshots. It needs its own scenes (a
  1024x512 cave and a moving streamed run) that keep at least one material
  absent. Time without the allocation hook, then count with `AllocationMeter`.
- Update the discovery text in `docs/interfaces/hud.md` (which also describes
  an active-chunk scan and discovery by painting that the code no longer has),
  `docs/interfaces/world-streaming.md`, `docs/interfaces/host-and-input.md`
  and PLAN.md.
- Keep today's results: a cave run counts every live chunk, including off
  screen; a streamed run counts only `StreamedRunCamera.visibleChunks`;
  discovery lasts the session and never shrinks; a sandbox discovers nothing.
- Out of scope: what counts as discovered and when; spreading a scan over
  frames; per-material counts in `SimulationCore`; scanning only dirty chunks
  (a skipped snapshot would lose changes) or only active chunks (changes what
  a cave run discovers).
- No showcase scenario: performance only.

## Acceptance

- `## Result` records median and p95 time and allocations per scan, previous
  and new, for the cave and the moving streamed scene, all from one Release
  `SimBenchmark --discovery-scan` process, with machine load and the view
  width measured.
- The host's scan is the `GamePresentation` type. The previous loop remains
  only as the reference for tests and the benchmark.
- After every scanned snapshot of a scripted cave session and a moving
  streamed session, the discovered set equals the reference's. The sessions
  cover a material in an unchanged chunk entering view, one appearing off
  screen in a cave, skipped snapshots and a run restart.
- A test shows that a scan finding nothing new makes zero heap allocations for
  both a cave and a streamed snapshot.
- The new median is at most 25% of the reference median in both scenes. A
  missed ratio is reported as missed, not loosened. If either new median is
  over 0.2 ms, the unchanged-buffer skip is added or `## Result` says why not.
- A hosted test drives the simulation worker and `GameModel.update(at:)` and
  sees a material become discovered.
- `GameModelDiscoveryTests` calls the shipped scanner instead of its own copy
  of the loop.
- `docs/interfaces/hud.md`, `world-streaming.md`, `host-and-input.md` and
  PLAN.md describe the shipped scan and no longer call its cost unmeasured.

## Result

The host's material discovery scan is now `MaterialDiscoveryScan` in
`GamePresentation`. It collects material bits straight from the counted chunks'
cells, eight cells to a word, without sorting the chunks or building sets, and
discovers what the previous loop discovered. The previous loop remains only in
`SimBenchmark`, as the reference for the tests and `--discovery-scan`.

One Release `SimBenchmark --discovery-scan` process, 600 ticks per scene,
Apple M3 (8 cores), load averages 24.05 / 27.90 / 42.43, streamed view 427
cells wide:

- Cave, 128 chunks, previous: median 3314.2 us, p95 31903.8 us, 19 allocations
  per scan (median and p95).
- Cave, new: median 133.3 us, p95 287.4 us, 0 allocations.
- Moving streamed, 49 chunks, previous: median 2836.5 us, p95 32658.3 us, 17
  allocations per scan (median and p95).
- Moving streamed, new: median 56.2 us, p95 126.7 us, 0 allocations.

The 25% ratio is met: 4.0% in the cave, 2.0% in the streamed run. The 0.2 ms
bound on the new median is met in both scenes (the cave p95 is above it). The
unchanged-buffer skip was therefore not added, and `SimulationCore` is
unchanged. It was also tried in the host over a byte-by-byte read and left the
cave median above 0.2 ms, because the simulation copies the buffers of the
chunks around active ones every tick while the host holds a snapshot.

Short chain: small goal (complexity 4, no hard area)

No showcase scenario applies: performance only.

Not verified: iPhone (no device evidence), the running app in a real window,
and the figures on a quiet machine.

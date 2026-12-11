---
id: world-streaming-host-priority-residency
title: Drive streamed-run residency from the camera's chunk priorities
status: inprogress
priority: 5
complexity: 7
track: perf
depends: [world-streaming-host-integration, on-demand-chunk-loading, chunk-priority-tracker, world-streaming-host-verification]
blocked-by: []
areas: [streaming, host, simulation-worker, sim-engine]
runner: claude
---

## Why
The streamed run keeps chunks resident by distance from a focus cell
(`StreamedWorld.advance(focus:)`: radii 4/6/8, install cap 4). A 509-cell view
that lags the character can reach chunk distance 5, which is resident only when
the install backlog is empty, so the renderer can show the unloaded fill at the
view edge for a few ticks (PLAN.md, "Replay claim is narrow"). The priority
steps (`StreamedWorld.recenter`, `advance` and `stream` taking `visible` and
`priorities`) load by what the camera sees, have a visibility proof for camera
edges of 130 to 509 cells and a benchmark with 0 missing visible ticks
(`SimBenchmark --streaming-priority`), but no host calls them. Serves PLAN.md
pillar "Scale and performance": no visible hole in the streamed world.

## Scope
- `Sources/SimulationCore/Session/StreamedRun.swift`: `init` and `advance` take
  the visible `ChunkRegion` and the priority map as plain inputs and call the
  priority overloads. The focus-radius overloads stay in `StreamedWorld` for
  `SimBenchmark --streaming`; `StreamedRun` no longer uses them. The core gains
  no dependency on presentation.
- `AppleHost/SimulationWorker.swift` (streamed path): owns one
  `ViewportTracker`, reset on every run start; each tick it builds the viewport
  from the character's camera center, calls `ViewportTracker.update` over the
  visible chunks grown by `StreamedWorld.priorityKeepGap`, and passes the result
  to the run. Character-before-tick order and the throw-before-change step stay.
- `AppleHost/GameModel.swift` palette scan and `AppleHost/MetalRenderer.swift`:
  read the same visible region as the worker where they use
  `StreamedWorld.visibleRadius` today.
- Docs: `docs/interfaces/world-streaming.md` ("Streamed run in the app") and
  PLAN.md describe the priority policy as the streamed run's policy, restate
  the replay claim and remove the distance-5 hole from the known limits.
- Non-goals: `StreamedWorld`'s priority rule, gaps or caps; prefetch of `.low`
  chunks; background generation (`world-streaming-parallel-generation`);
  priority-gated ticking of Cave Run.

Assumption: the worker models the view as the 509 × 509-cell square that
`StreamedRun.viewEdgeCells` already uses for the focus clamp, not the drawable's
real size. Every view the host draws lies inside it, the tick stays independent
of window size, and replay depends on seed, start and inputs only.

## Acceptance
- A host test drives a scripted descent of the guide corridor and a gallery
  traverse and asserts after every tick that every chunk intersecting the
  509-cell view is in `residentChunks`.
- A core test shows the same script leaves a visible chunk non-resident for at
  least one tick under the focus policy, or the Result states that the hole
  could not be reproduced and why.
- `StreamedRunReplayTests` pins a new golden for the priority-driven run, and
  `scripts/replay-gate.sh` cross-checks it; two runs with the same seed, start
  and inputs match.
- Resident chunks never exceed `StreamedWorld.maxResidentSimulationChunks` in
  the scripted runs, and `SimBenchmark --streaming-priority` still passes.
- Debug-panel tick and publish times of a streamed descent in the Release app
  are quoted before and after, labelled local Mac only, and stay inside the
  8 ms tick budget.
- Release screenshots of a `corridor:2048` descent and a `gallery:0` traverse
  with no unloaded fill, recorded with `goalq.py visual`.
- If a visible hole still appears at a supported camera size, the Result gives
  the measured case (camera size, speed, tick count) for a follow-up goal.
- Showcase scenario: exempt (residency policy, no new interaction); the Result
  says so.

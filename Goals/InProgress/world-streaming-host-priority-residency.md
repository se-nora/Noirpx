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

## Result

Streamed runs keep chunks resident by the camera's chunk priorities (visible+4
loaded, visible+5 kept, 8 installs per tick) instead of the focus radii.
`SimulationWorker` owns one `StreamedRunCamera` per run (509-cell square view
and `ViewportTracker`) and the `GameModel` palette scan reads the same view.
`StreamedRun` takes a residency closure rather than a plain visible region and
priorities: the focus is only known after the character moved inside
`advance`, so plain inputs would be one tick stale. The core has no
presentation dependency. A snapshot bundle now carries the previous publish's
duration in `publishTimeUs`.

**No hole was reproduced, so this is not a fix of an observed one.** Under the
focus policy the same scripted corridor descent and gallery traverse have 0
ticks with a non-resident chunk in the grown view
(`testFocusPolicyGrownViewHoleCount`). A chunk crossing adds at most 25 chunks
to the radius-6 window, installed within 7 ticks at 4 per tick, while the
character needs at least 21 ticks to reach the next crossing, so no backlog is
left when those chunks come to distance 5. No hole appeared under the priority
policy either.

- Host test: every chunk intersecting the 509-cell view, grown by the camera lag, is
  resident after every tick of the descent and the traverse. Hosted suites
  `StreamedRunHostTests`, `PaintStrokeWorkerTests`, `SandboxWorkerTests`,
  `HostPhasedScheduleTests`, `LevelCompleteTransitionTests`: 70 passed on
  generator v2 (the host scripts walk the SwiftPM `StreamedRunTests` seed
  `0x5717_EA3D_0000_0011`).
- New streamed golden `0x78d06712ac2b54ac` (generator v2, phased schedule,
  equal on 1, 2 and 4 workers); replay-gate cross-check OK. Peak resident
  chunks 323 on both host scripts (221 under the focus policy, measured on
  generator v1), within `maxResidentSimulationChunks`.
- Scenario fingerprints moved with the residency: `guide-corridor-descent`
  `0e0cfc6955eec433` to `e6e33e134b33b624`, `streamed-lava-band`
  `91d54c59cf055316` to `f91a5a66cc463f27`, `streamed-band-boundary`
  `cc24687ff04517b5` to `fd4314a20ea2e808`. The guide corridor descent still
  reaches depth 600 at tick 186, now after 102 chunk installs (78 under the
  focus policy).
- Streamed sandbox scenarios (`StreamedSandboxRunner`) stream by the same
  `StreamedRunCamera` residency, passed in as a `SimulationCore`
  `StreamedRunResidencySource`, so `SandboxScenarios` still imports only
  `SimulationCore`.
- `SimBenchmark --streaming-priority` was **not run from the command line**
  (permission denied in the pass). The slow suite
  `StreamedWorldPrioritySlowTests`, which runs the same driver's full descent,
  passed (2 tests). The change does not touch `StreamedWorld` or the benchmark.

### Timing (local Mac only, not device)

Per-bundle `tickTimeUs` and `publishTimeUs` from `SimulationWorker`, collected
by an uncommitted hosted probe (`.goal/TimingProbeTests.swift` in the goal
worktree). Release, `ENABLE_TESTABILITY=YES`, `CODE_SIGNING_ALLOWED=NO`; start
`corridor:2048`, same seed and input script, 600 ticks and 1247 cells of
descent on both sides. "Before" is the focus policy with the publish-time fix;
"after" is the priority policy with the camera step inside `tickTimeUs`.
Microseconds, p50 / p95 / max, in run order:

| Run | Load (1 min) | Tick | Publish |
|---|---|---|---|
| before 1 | 7.55 | 239 / 662 / 7231 | 539 / 563 / 622 |
| after 1 | 8.45 | 236 / 845 / 5549 | 425 / 454 / 464 |
| before 2 | 7.25 | 213 / 636 / 6676 | 492 / 507 / 3034 |
| after 2 | 6.59 | 301 / 1069 / 7521 | 521 / 570 / 740 |
| before 3 | 8.06 | 261 / 712 / 7436 | 543 / 562 / 812 |
| after 3 | 13.36 | 302 / 1054 / 7199 | 519 / 587 / 899 |

Median of the three p95 values: tick 662 before, **1054 after**; publish 562
before, **570 after**. Both are within 8,000 us; publish p95 is also within the
2 ms publish budget (information only). Tick 1's publish sample is 0 (the start
bundle is not timed) and is excluded; the other 599 are non-zero. The debug
panel shows neither time.

### Screenshots and exemptions

Headless Release captures, one frame each while moving, show no unloaded fill:
`corridor:2048` (seed 3825046731398526288, (7615, -2225) to (7708, -2372)) and
`gallery:0` (seed 408311601052277169, (9214, -4167) to (9408, -4266)).
Showcase scenario: exempt (residency policy, no new interaction).

### Not verified

- iPhone performance and real-window presentation.

Follow-up: no new goal. `Goals/Todo/debug-panel-timing-telemetry.md` already
covers the panel lines; its publish-time ordering fix is delivered here, so its
injected-clock test should pin the behaviour and the panel lines belong in its
scope.

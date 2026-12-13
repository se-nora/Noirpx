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
  `HostPhasedScheduleTests`, `LevelCompleteTransitionTests`: all 70 pass (69 in
  one run; the one seed-dependent `StreamedRunHostTests` case passed with its
  suite, 20 of 20, after the host scripts moved to the SwiftPM
  `StreamedRunTests` seed `0x5717_EA3D_0000_0011`).
- New streamed golden `0x78d06712ac2b54ac` (generator v2, phased schedule,
  equal on 1, 2 and 4 workers); replay-gate cross-check OK. Peak resident
  chunks 323 under the priority policy and 221 under the focus policy, within
  `maxResidentSimulationChunks`.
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
- The distance-radius residency stays in `StreamedWorld` only for
  `SimBenchmark --streaming`, so the `visibleRadius` text in
  `docs/interfaces/world-streaming.md` is deliberate.
- `SimBenchmark --streaming-priority` passes: `MISSING_VISIBLE_TICKS=0`,
  `MISSING_SIMULATED_TICKS=0`, tick p95 625 us, peak resident 268 chunks.

### Timing (local Mac only, not device)

Per-bundle `tickTimeUs` and `publishTimeUs` from `SimulationWorker`, collected
by an uncommitted hosted probe (`.goal/TimingProbeTests.swift` in the goal
worktree). Release, `ENABLE_TESTABILITY=YES`, `CODE_SIGNING_ALLOWED=NO`; start
`corridor:2048`, 600 ticks, two seeds; cells descended and final position are
identical on both sides (1247 cells on seed `0x…0016`, 1452 on `0x…0011`).
"Before" is current `main` (focus policy) with the publish-time fix; "after" is
this branch, with the camera step inside `tickTimeUs`. Three alternating runs a
side, 1-minute load 5.8 to 8.1. Median of the three p95 values, microseconds:

| Seed | Tick before | Tick after | Publish before | Publish after |
|---|---|---|---|---|
| `0x…0016` | 387 | **675** | 332 | **374** |
| `0x…0011` | 337 | **626** | 336 | **373** |

The priority policy costs about 290 us of tick p95. The worst single sample was
1,703 us, inside the 8,000 us budget. The times come from the probe; the debug
panel shows neither.

### Screenshots and exemptions

Headless Release captures show no unloaded fill, judged by eye (no pixel
sampling): `corridor:2048` (seed 13163658204222145115, (8078, -2263) to
(8198, -2342)) and `gallery:0` (seed 16661834816812889748, (9214, -2500) to
(9161, -2506), less than one chunk). Each is a single frame of a settled view,
about 90 ticks or more after the character had stopped, so a hole lasting a few
ticks could not appear in it. The per-tick host test carries the no-hole claim.
Showcase scenario: exempt (residency policy, no new interaction).

### Not verified

- What is on screen during motion.
- iPhone performance and real-window presentation.

Follow-up: no new goal. `Goals/Todo/debug-panel-timing-telemetry.md` already
covers the panel lines; its publish-time ordering fix is delivered here, so its
injected-clock test should pin the behaviour and the panel lines belong in its
scope.

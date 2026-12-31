---
id: snapshot-publisher
title: One module publishes every snapshot bundle
status: inprogress
priority: 6
complexity: 6
epic: engine
depends: [starting-run-cache-hosted]
blocked-by: []
areas: [simulation-worker, app-host, rendering, capture-tools, tests-infra]
runner: claude
---

## Why

PLAN.md "Snapshot ownership (host-side)" says each tick produces an immutable
`SnapshotBundle`, published through a double buffer. No single place does that
today:

- `SimulationWorker` spells out the publish step at six sites: two run
  baselines, the Cave Run tick, the failed Cave Run tick, the streamed tick and
  the sandbox. Each builds the bundle, writes the buffer and calls
  `onBundlePublished`; four of them also time it. Four more sites publish
  `.empty`. The order of these steps is a contract that every site must repeat.
- `SnapshotBundle` has three builders that repeat the same wand facts and the
  same `RenderFrameBuilder.make` arguments. One of them, `fromIncremental`, is
  called by tests only, so those tests check a path the game never runs.
- Building a Cave Run bundle changes the run: `from` empties its dirty and
  removed sets. The sandbox copies its run to avoid that. Nothing needs the
  emptying, because `Simulation.advance` clears both sets itself at the start of
  every tick, and the streamed builder has never emptied them.
- `RenderFrame.materialDirtyRects` has no consumer outside tests, and the
  worker's `previousSnapshot`, its only input, is always nil.

The project owner settled every design decision below. This is a refactor: what
the player sees and hears does not change.

## Scope

### 1. The module

Add `AppleHost/SnapshotPublisher.swift` (with its `project.pbxproj` entries).
`SnapshotPublisher` owns the double buffer, the timing log, the creature
animation tracking and the `onBundlePublished` callback. `SimulationWorker`
keeps the run, the step count, the run generation and the wand controller, and
passes in what a bundle needs. The publisher has four calls:

| Call | Used for | Timed |
|---|---|---|
| `publish` | a tick of a Cave Run (a failed one too), a streamed run or the sandbox | yes; the tick time is optional, nil for the sandbox reset bundle |
| `publishBaseline` | the first bundle of a Cave Run or streamed run | no |
| `publishEmpty` | the four `.empty` publishes | no |
| `beginRunGeneration` | drops undrained timing samples and resets the creature animation tracking | not a publish |

- `publish` and `publishBaseline` take one input type that covers the three
  kinds of run, so a caller cannot combine facts that do not belong together.
  Its exact shape is the implementer's choice.
- The order stays: start the clock, build, `onPublishBuildForTesting`, write the
  buffer, record the timing, `onBundlePublished`. The callback keeps its
  contract: synchronous, in publish order, on the publishing thread.
- The bundle builders move into this file and are private to it. The wand facts,
  the `RenderFrameBuilder.make` call and the fixed values a streamed run has no
  source for are each written once.
- `GameModel` and the renderer keep asking `SimulationWorker` for the latest
  bundle and the timing samples; the worker forwards to the publisher.
- Both testing hooks stay: `onPublishBuildForTesting` and `publishForTesting`
  (writes the buffer only: no timing, no callback). Tests keep reaching them
  through the worker.

### 2. Publishing no longer changes the run

- The publisher does not call `takeDirtyChunks()` or `takeRemovedChunks()`, and
  takes the run without `inout`. The sandbox no longer copies its run for this.
- One value differs, and only once a run is dead or its level is complete:
  `CaveRun.advance` then returns before the simulation step, so
  `incrementalSnapshot` and `snapshot.chunks.dirty` repeat the last tick's
  chunks instead of being empty. The renderer uploads the same pixels again and
  the world map ignores a repeated tick.
- A publisher must not keep a run after the call returns: a held copy makes the
  next tick copy the run's storage.
- Reading `snapshot` still writes a cache that plain copies of a run share, so
  the detached copies of `StartingRunCache` stay as they are.

### 3. Deletions

- `SnapshotBundle.fromIncremental`.
- `RenderFrame.materialDirtyRects`,
  `RenderFrameBuilder.computeMaterialDirtyRects`, the `previousSnapshot`
  argument of `RenderFrameBuilder.make` and the worker's `previousSnapshot`.
  `Sources/CaptureComparison/ScenarioRender.swift` and about 25 test files only
  lose an argument.

### 4. Tests

- Tests that call `SnapshotBundle.from` or `fromIncremental`
  (`PlayerStatusFlagsProductionTests`, `LevelCompleteTransitionTests`,
  `StreamedRunHostTests`) publish through a real `SnapshotPublisher` and read
  the bundle back. A test that compared the two builders keeps the half about
  the path the game runs. Tests that build a bundle by hand with the memberwise
  initializer stay as they are.
- Delete the tests that cover only deleted code: in `RenderFrameContractTests`,
  `testMaterialDirtyRectsMatchChanges`, `testThermalChangesProduceDirtyRects`
  and `testDirtyRectsSortedChunkOrder`. Read each first; an assertion about
  something that stays moves to another test.

### 5. Docs and goals

- Add `docs/GLOSSARY.md`, linked from AGENTS.md (`merge-goal.sh` rejects new
  files at the top level). Each entry has a one or two sentence definition and
  no implementation details:
  - **Snapshot bundle:** everything the game shows for one moment of a run.
  - **Publish:** to make a **snapshot bundle** the latest one and announce it.
  - **Baseline:** the first **snapshot bundle** of a run, before any tick.
- Bring up to date: PLAN.md "Snapshot ownership (host-side)",
  `docs/interfaces/host-and-input.md` (streamed bundle, sandbox publishing, run
  generation, the `RenderFrame` field list), `docs/interfaces/snapshots-digest.md`,
  and the comments in `IncrementalBenchmark.swift` and
  `SimulationCopyIndependenceTests.swift` that say the host drains.
- Open goals that name `SnapshotBundle.from(streamed:)` (`grep -rl` in
  `Goals/`; today `streamed-run-player-statuses`, `streamed-run-kill-count` and
  `streamed-guard-presentation`) name the new place instead. Leave a goal
  another pass has claimed alone and say so in `## Result`.

### Non-goals

- Any behaviour change in `SimulationCore`. `takeDirtyChunks()` and
  `takeRemovedChunks()` stay, for the benchmarks and core tests.
- What a failed tick does, for either kind of run.
- Bundle fields other than those named above, and real values for the fixed
  streamed-run ones (they have their own goals).
- The chunk atlas and `SnapshotBundle.incrementalSnapshot`
  (`chunk-atlas-removal`), and measuring publish time
  (`snapshot-incremental-apple-host-timing`).

## Acceptance

- [ ] `grep -rnE 'fromIncremental|[mM]aterialDirtyRects' AppleHost AppleHostTests Sources Tests docs PLAN.md README.md`
      returns nothing, and
      `grep -rn 'previousSnapshot' AppleHost AppleHostTests Sources Tests`
      returns only the unrelated input snapshot in `KeyboardMouseAdapterTests`.
- [ ] `grep -rnE 'takeDirtyChunks|takeRemovedChunks' AppleHost` returns nothing.
- [ ] In `AppleHost/`, only `SnapshotPublisher.swift` builds a bundle from a run,
      writes the double buffer, records publish timings or calls
      `onBundlePublished`.
- [ ] A test publishes a ticked Cave Run and finds its `incrementalSnapshot` and
      session digest the same before and after.
- [ ] A test covers the order for each kind of run: when the callback runs, the
      buffer already holds that bundle and the timing sample is recorded.
- [ ] A test shows that a baseline and an empty publish record no timing sample
      and do notify.
- [ ] `WorkerTimingTelemetryTests`, `CreatureAnimationHostTests` and
      `HostPhasedScheduleTests` pass unmodified, including
      `testAdvancingAndCommandsMutateTheRunWithoutCopyingItsStorage`.
- [ ] No other assertion is weakened. `## Result` lists every deleted test with
      its reason.
- [ ] Digest pins and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] `scripts/checks.sh <worktree> --quick` and `--full` pass; the macOS and
      iOS builds succeed with no new warning.
- [ ] The Release macOS app, launched muted, shows a Cave Run, a streamed run
      and a sandbox scenario as before, and a restart shows the new run.
- [ ] Pure refactor: no showcase scenario.

## Result

Every snapshot bundle is now built, buffered, timed and announced by one
module, `AppleHost/SnapshotPublisher.swift`. Publishing no longer changes the
run, and `fromIncremental`, the material dirty rects and the previous snapshot
are gone. What the player sees is meant to be unchanged.

One value difference: the dirty and removed chunk sets can now repeat the
previous tick's entries in bundles of a dead run, a completed level and a failed
Cave Run tick (the goal text omits the failed tick). The renderer re-uploads
equal pixels and the world map ignores a repeated tick.

Deleted tests, all in `RenderFrameContractTests`; each asserted only on the
removed `RenderFrame.materialDirtyRects`:

- `testMaterialDirtyRectsMatchChanges`
- `testThermalChangesProduceDirtyRects`
- `testDirtyRectsSortedChunkOrder`

Tests that compared the two cave builders keep the half about the published
bundle: `testRenderFrameCarriesExitBoundaryRowOnFullAndIncrementalPaths` is now
`testRenderFrameCarriesExitBoundaryRow`, `testCaveBundlesCarryTheWitch` is now
`testCaveBundleCarriesTheWitch`, and the non-resident-chunks test asserts the
one published cave bundle. The `PlayerStatusFlagsProductionTests` builder tests
are renamed to the published bundle.

No open goal naming the old builder was claimed, so all were updated. No
showcase scenario (pure refactor).

No stage ran `checks.sh --full` before delivery; the delivery run is the one
that has to run it.

Not verified: publish time and frame rate (not measured, no speedup claimed),
iOS on a device (simulator build only), the windowed app (the before/after
captures come from the headless host, without audio), creature appearance in the
sandbox captures, and frame-exact equality of the captures apart from the
finished sandbox frame. One streamed capture shows a small glowing orange object
that the baseline capture, 33 ticks earlier, does not; it was not traced.

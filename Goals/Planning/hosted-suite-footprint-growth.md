---
id: hosted-suite-footprint-growth
runner: claude
title: Find what the hosted test host still holds late in the suite
status: planning
priority: 40
complexity: 4
track: tooling
depends: []
blocked-by: []
areas: [tests-infra, host]
---

## Why

In one clean hosted run (2026-12-24, 1049 tests, 0 failures, one host process)
the host's footprint rose from 171 MB after test 794 to 363 MB after test 1049,
with no drop above 1 MB. The rise is not steady over the whole suite: it was
already 351 MB after test 600 and fell again before test 794. It is far below
the 6144 MB ceiling, so nothing fails today. The cause is unknown: objects that
outlive their test, caches, or the allocator keeping freed pages.

MB values are rounded down; 1 MB = 1048576 bytes.

## Scope

1. Confirm the rise in a second clean run, using the hosted step's memory
   report. A run whose log contains `Restarting after unexpected exit` does not
   count: every relaunch resets the footprint.
2. Check that the objects each of these tests creates are gone after teardown (a
   weak reference is nil). They grew most in the last 255 tests:
   - `RunSavePermadeath...` `testAppRestartLoadOneSlotDieEmptiesBoth`, +40 MB
   - `SimulationWorkerInputTests` `testHeldJumpPersistsWithoutRewrite`, +35 MB,
     and `testJumpPressFiresOnceFromOneWrite`, +13 MB
   - `RunLoadTransitionTests` `testSaveQuitOpensSavePickerWritesNothing`, +15 MB
   - `StreamedRunSaveSlot...`
     `testHurtStreamedRunKeepsVitalsThroughSaveAndQuitAndRestartHeals`, +15 MB,
     and `testRestartAndNewRunStayStreamedAfterStreamedLoad`, +12 MB
   - `SoundCatalogTests` `testEveryTakeDecodesToMonoFramesThatStartWithSound`,
     +14 MB

   Also check `HeadlessStateRouteTests` `testEveryRouteReachesItsScreen`: +540 MB
   at its end, mostly released within twelve tests.
3. Fix each reference cycle found.

Leads, none confirmed:

- Only for tests that start the simulation thread (the `GameModel` default, as
  in `RunLoadTransitionTests`): the thread closure captures the worker weakly,
  but `self?.runLoop()` keeps it alive until `stop()`, which `GameModel.deinit`
  calls. A model that is never released therefore keeps its worker and world.
- `RunSavePermadeathHostTests` and `StreamedRunSaveSlotHostTests` build their
  models with `startsSimulationThread: false`, and `SimulationWorkerInputTests`
  never starts its worker. Look at references the tests hold and at caches.
- `SoundCatalogTests` creates no model, worker or headless host. Look at decoded
  audio and caches.

Non-goals: the memory ceiling, the headroom gate, and caches meant to live as
long as the process.

## Acceptance

1. Every test listed in Scope has a deallocation check, or a stated reason why
   it needs none.
2. Every cycle found is fixed, with a check that fails without the fix.
3. `## Result` compares the last 255 tests of a clean run before and after the
   fixes, or states that no checked object outlives its test and names what
   holds the memory.

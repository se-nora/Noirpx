---
id: hosted-suite-footprint-growth
runner: claude
title: Check that hosted tests free what they create
status: todo
priority: 44
complexity: 4
epic: performance
depends: []
blocked-by: []
areas: [tests-infra, host]
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

The hosted tests are part of the merge gate, and their host has a 6 GiB memory
ceiling. In a clean hosted run of 1049 tests on 2026-12-24, the host footprint
grew from 171 MB after test 794 to 363 MB after test 1049 with no drop above 1
MB. It was 351 MB after test 600 and fell later, so this may be allocator
retention and not a leak. A leaked `GameModel` would also keep a simulation
thread alive, which matters for the app as much as for the tests.

## Scope

- First take one `scripts/checks.sh <worktree> --full` run and read
  `.build/checks-logs/hosted-memory.tsv`. A step log that contains
  `Restarting after unexpected exit` does not count.
- Add one deallocation helper in `AppleHostTests` (a weak reference checked
  after the test drops its strong ones, as
  `PublishedBundleRetentionTests.testModelIsFreedAfterPublishCallbacksFire`
  does). A new file is added to `Noirpx.xcodeproj`.
- Apply it to every `GameModel` and `SimulationWorker` created by:
  - `testAppRestartLoadOneSlotDieEmptiesBoth` in `RunSavePermadeathHostTests`
  - `testHeldJumpPersistsWithoutRewrite` and `testJumpPressFiresOnceFromOneWrite`
    in `SimulationWorkerInputTests`
  - `testSaveQuitOpensSavePickerWritesNothing` in `RunLoadTransitionTests`
    (`GameModelTitleScreenTests.swift`)
  - `testHurtStreamedRunKeepsVitalsThroughSaveAndQuitAndRestartHeals` and
    `testRestartAndNewRunStayStreamedAfterStreamedLoad` in
    `StreamedRunSaveSlotHostTests`
  - `HeadlessStateRouteTests.testEveryRouteReachesItsScreen` (540 MB at its
    end, mostly released within 12 tests)
- `SoundCatalogTests.testEveryTakeDecodesToMonoFramesThatStartWithSound` creates
  no model; record that instead of a check.
- Every object that outlives its test is a bug. Break the reference in the app
  or close it in the test, whichever holds it, and keep the check.
- Lead, not proven: `SimulationWorker.start()` keeps the worker alive while
  `runLoop` runs, and only `GameModel.deinit` calls `stop()`, so a cycle on the
  model would keep both.
- If everything is freed, the checks stay and no other code changes. Name a
  holder of the remaining memory only if a check or `heap` shows it.

Out of scope: the memory ceiling, the headroom gate, caches that live as long as
the process by design.

## Acceptance

- [ ] Every test listed above has a deallocation check, or `## Result` says why
      it has none.
- [ ] Every object found alive is freed by a fix, and its check fails without
      the fix.
- [ ] `## Result` compares the growth over the last 255 tests of a clean run
      before and after, or states that no checked object outlives its test.
- [ ] The full hosted suite passes and the step log has no
      `Restarting after unexpected exit`.

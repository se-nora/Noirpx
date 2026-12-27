---
id: sanctuary-exit-failure-fail-closed
title: A failed sanctuary exit shows an error
status: inprogress
priority: 30
complexity: 3
track: infra
depends: [level-request-failure-fail-closed, host-error-visible]
blocked-by: []
areas: [app-host, simulation-worker]
---

## Why

PLAN.md pillar 4 (run structure): a failure the run cannot recover from is
reported explicitly, never swallowed. Two worker paths bump `runGeneration`
before the fallible step that follows, so a failure leaves the run under a new
generation and the host's once-per-generation guards no longer hold. Found by
reading code; not observed.

1. `SimulationWorker` handles `.exitSanctuary` by calling `beginRunGeneration()`
   before `run.exitSanctuary()` returns. `CaveRun.exitSanctuary` returns nil
   when the next level cannot be built; `applyRunControl` then returns false
   without reporting anything. The run stays in the sanctuary (`caveRun` is
   untouched) under generation+1 and the player sees nothing.
2. The cave branch of `applyLoad` calls `endSandbox()` and `beginRunGeneration()`
   before `SaveCodec().decodeRun` / `CaveRun.restore`; the streamed branch
   decodes first. After a failed `.nextLevel` (run latched at the exit, host
   latch `levelCompleteRequestGeneration` equal to the old generation), a failed
   cave load bumps the generation, the next bundle carries a generation the host
   has not latched, and `GameModel.update` sends `.nextLevel` once more and
   shows the same error once more (no loop).

Both are the same rule: bump the generation only after the step that can fail
has succeeded.

## Scope

- `AppleHost/SimulationWorker.swift`: one helper (for example
  `applyLevelBuild(_ next: CaveRun?)`) used by `.nextLevel` and `.exitSanctuary`.
  With a built run it does `beginRunGeneration()`, `applyRunControl({ next })`
  and `restartReplayRecording()` on success; with nil it calls
  `onNextLevelFailed?(runGeneration)` and changes nothing else. The sanctuary
  case of `.nextLevel` (entering a sanctuary) is not a build and is unchanged.
- Cave branch of `applyLoad`: decode, `CaveRun.restore`, `setAudioPlayback` and
  the `WandController` rebuild first; then `endSandbox()` and
  `beginRunGeneration()`; then the `caveRunSession` swap and `applyNewRun`. Lift
  the "decoded in full before anything changes" comment so it covers both
  branches. A refused cave load no longer ends a running sandbox (the host
  cannot send a load on a sandbox screen; the streamed branch already behaves
  this way).
- Host: reuse `onNextLevelFailed`, `handleNextLevelFailed` and
  `nextLevelFailureMessage` ("Next level failed. Start a new run."): the build
  is deterministic in seed, level, size and modifiers, so pressing Continue
  again would fail again, and "Start a new run" is right for the sanctuary too.
  Update the doc comments to say the next level could not be built at the level
  exit or the sanctuary exit. Keep the staleness guard (`pendingRunRequest ==
  nil`, bundle generation equals the reported one). The handler must not set
  `debugPanelOpen`: `host-error-visible` removes that line first and the panel
  would cover the sanctuary.
- Test seam: widen `failsNextLevelBuildForTesting` so it fails every next-level
  build (`.nextLevel` build and `.exitSanctuary`); update its doc comment. A
  test that needs a sanctuary enters it first and sets the flag afterwards
  (enter via `caveRunForTesting.requestLevelComplete()` and `.nextLevel`, as
  `SanctuaryRerollHostTests` does).
- Tests in `AppleHostTests/LevelBuildFailureTests.swift`; the damaged-cave-save
  writer in `RunLoadOffMainHostTests.swift` (`writeDamagedCaveSave`, bytes from
  index 24 set to 0xFF) is private: copy it or move it to a shared test helper.

Non-goals: `.restart`, `.newRun`, `.newStreamedRun`, `.startSandbox` (they bump
before a fallible step on purpose, the host asked for a new run); a distinct
sanctuary message; a retry button; a failed `applyRunControl` that leaves the
old run in place (possible follow-up, note it in `## Result` if confirmed).

## Acceptance

- `LevelBuildFailureTests`: enter a sanctuary, set the flag, call
  `model.exitSanctuary()`, pump and settle. The error message equals
  `nextLevelFailureMessage`, `debugPanelOpen` is false, `runGenerationForTesting`
  and the bundle's `runGeneration` are unchanged, and the run is still
  `.inSanctuary`. The sanctuary is still usable: a gold grant plus a purchase
  (or a perk) applies, and a second exit reports again with the generation
  still unchanged.
- `LevelBuildFailureTests`: `failAtExit` sends exactly one `.nextLevel`; then
  pause, write a damaged cave save, `try model.loadRun(slot:)`, pump and settle
  (the load fails), resume, and play 5 frames: no further `.nextLevel` is sent,
  the generation is unchanged, and the error message is still shown once.
- Both new tests fail against the previous worker code (generation changed,
  extra `.nextLevel`); the regression-test run on `main` is reported as
  `RED ON MAIN`.
- `LevelBuildFailureTests` and `RunLoadOffMainHostTests` otherwise pass; the
  bytes-versus-slot load equality test still passes.
- `swift test` passes; the macOS app builds and launches.
- Showcase: the sandbox cannot fail a build, so no scenario fits; `## Result`
  says so. Unverified to name: the message on screen (needs a test-only
  injection), a real build failure, iPhone.

## Result

The sanctuary-exit half was already on `main` (bb839845f): `.exitSanctuary`
bumps the generation only after the build succeeds and reports a failed build.
This delivery adds the same rule to the Cave Run branch of `applyLoad`: decode,
restore and wand rebuild first, then end the sandbox and start the new run
generation. A refused save now changes nothing, a running sandbox included.
`docs/interfaces/host-and-input.md` and `PLAN.md` say so.

Three tests pinned the old behaviour and have new expectations:
`testFailedLoadAfterSandboxIsNeverTakenForARun` and
`testRefusedLoadKeepsSandboxMode` (both renamed) and
`testFailedLoadPlaysNoStinger`.

Regression evidence: with `SimulationWorker.swift` still identical to `main`'s,
five tests failed in the goal worktree, among them the two new load tests
(generation 2 instead of 1, and one extra `.nextLevel`). No run on a `main`
checkout: the build there was denied by the pass's permission mode.

No showcase scenario: the sandbox cannot fail a level build or a load.

Not verified:

- `testSaveRefusedAtRestoreKeepsSandboxAndGeneration` was never run against the
  old worker; that it fails there is reasoned from the code.
- The failure message on screen, and a real (not injected) level build failure.
- A damaged-slot load in the running app: the headless pause menu showed no
  save-slot controls, so the visual check is recorded UNVERIFIED.
- iPhone.

Follow-up, read from the code and not confirmed by a test: a throwing level
build in the other worker paths publishes an empty bundle without clearing
`caveRun`. The two paths of this goal pass an already built run.

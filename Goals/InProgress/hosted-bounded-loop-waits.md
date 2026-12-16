---
id: hosted-bounded-loop-waits
title: Hosted test wait loops bounded by time, not by iteration count
status: inprogress
priority: 5
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`hosted-test-wall-clock-guards` moved every wall-clock deadline in
`AppleHostTests/` onto one shared 600 s limit, `hostTestHangLimit` in
`AppleHostTests/HostTestWaits.swift`. Two kinds of wait loop were left outside
that grep because they carry no deadline. A loop bounded by an iteration count
(the camera-settle loop in `MetalRendererTests.swift` near line 450: 200
iterations of 20 ms) gives up after a fixed few seconds of wall time, however
slow the machine is. A loop with no bound at all (the two synchronous pump loops
`while model.simulationWorker.runStartsApplied() < request` in
`PlayerStatusFlagsProductionTests.swift`, near lines 113 and 173) hangs the
host with no message when the event never fires. Under background-priority
delivery gates both fail or hang as the short waits did.

## Scope

- In `AppleHostTests/`: inspect each loop named above and any other
  `for`/`while` loop that waits for an event on the clock (a sleep or a RunLoop
  pause inside it), found with
  `grep -rnE "for _ in 0\.\.<[0-9_]+|while .*(runStartsApplied|loadingProgress)" AppleHostTests`
  and a read of the hits.
- Convert real waits to deadline loops built from `hostTestHangLimit`, each
  failing with a message that names what never happened. A loop that already
  returns as soon as its condition holds stays that fast.
- Leave tick-driven simulation loops alone (a fixed number of simulation ticks
  is the behaviour under test, not a wait); each loop is listed in `## Result`
  with its disposition, wait or tick-driven.
- Non-goals: waits already on `hostTestHangLimit`, `Tests/` waits,
  `scripts/headless-states/*.script` (`headless-route-wait-hang-limit`).

## Acceptance

- Every loop in `AppleHostTests/` that waits on an event is bounded by a deadline
  derived from `hostTestHangLimit` and has a failure message; the Result lists
  each loop examined with its disposition.
- With `hostTestHangLimit` lowered to a few seconds (local, not committed), a
  converted loop whose event never fires fails with its message in about that
  time instead of hanging or passing silently; the failure text is quoted in
  `## Result`.
- The touched suites (`MetalRendererTests`, `PlayerStatusFlagsProductionTests`)
  pass at default priority, and `NOIRPX_WARNING_GATE=1 scripts/checks.sh
  <worktree> --quick` passes.

## Result

Hosted tests no longer give up on the camera settle after a fixed count of
draws, or hang without a message when a run start is never applied: both waits
now end at `hostTestHangLimit` with a failure that names what never happened.
One frame-count pause in `GameModelTitleScreenTests` became a worker
stop/start barrier. Only test files changed.

### Loops examined

The union of the two greps over `AppleHostTests/`
(`for _ in 0\.\.<[0-9_]+|while .*(runStartsApplied|loadingProgress)` and
`while |RunLoop\.main\.run|Task\.sleep|Thread\.sleep|usleep|for _ in 0\.\.<`).
Line numbers are after the change. A sleep or RunLoop line inside a loop is
covered by that loop's row. File names are `<name>Tests.swift`.

| Loop or line | Disposition | Reason |
|---|---|---|
| MetalRenderer:456 (camera settle) | converted | was 200 iterations of 20 ms; now a deadline with a failure message |
| PlayerStatusFlagsProduction:109 (`pumpUntilRunStartApplied`, called at :130 and :187) | converted | replaces two unbounded `runStartsApplied` pump loops |
| GameModelTitleScreen:1325-1326 | converted | `pumpFrames(model, 20)` replaced by `stop()`/`start()` of the paused worker |
| MetalRenderer:32, :562, :570, :968 | already bounded | on `hostTestHangLimit` |
| CraftingDelivery:48; GameModelDisplayState:52, :194; GameModelMusic:73; GameModelSandbox:112 | already bounded | on `hostTestHangLimit` |
| GameModelTitleScreen:582, :609, :647, :768, :801, :870, :951, :1254, :2357 | already bounded | on `hostTestHangLimit` |
| StreamedRunHost:287, :383, :470; StreamedRunSaveSlotHost:80, :96 | already bounded | on `hostTestHangLimit` |
| AudioCreatureVocal:177; AudioEngine:48, :226; AudioEngineMusicLayers:488; SpatialAudioEngine:41 | already bounded | on `hostTestHangLimit` |
| LightingFrameRing:101, :114, :482; MusicStream:57 | already bounded | on `hostTestHangLimit` |
| MetalRenderer:229, :419 | tick-driven | scenario pumps and a capped descent in ticks |
| PlayerStatusFlagsProduction:205 | tick-driven | three run advances |
| GameModelTitleScreen:15, :513, :979, :1202 | tick-driven | fixed simulation ticks |
| GameModelSandbox:76, :100, :442, :474; SandboxWorker:55, :67, :181, :199, :220, :262, :393 | tick-driven | until the scenario finishes, or a fixed or capped tick count |
| PublishedBundleRetention:80, :107; LevelCompleteTransition:75, :158, :216, :235, :423, :651, :722 | tick-driven | pump or update counts and caps, no sleep |
| StreamedRunHost:102, :208, :229, :244, :627, :795, :874, :987, :1008, :1037, :1088 | tick-driven | fixed or capped tick counts |
| StreamedRunSaveSlotHost:127, :204, :465, :568 | tick-driven | capped pumps and command enqueues |
| CraftingDelivery:99 | no wait | one craft per capacity slot |
| GameModelTitleScreen:476 | no wait | twenty seed digit taps |
| AudioCreatureVocal:156; AudioEngine:236; AudioEngineMusicLayers:49, :159; GameModelMusic:63, :120 | no wait | counted plays or crossfade steps |
| AudioEngineOcclusion:174; AudioRateResampler:207; ContactSoundResolution:156; MusicDirector:147, :163; MusicStream:45; SpatialAudio:64, :291; WorkerWandOwnership:164 | no wait | counted or CPU-only loops |
| LightingFrameRing:211, :214, :232, :268, :298, :328, :336, :416, :472 | no wait | counted draws; their waits go through the bounded `idle(gate)` |
| CraftingDelivery:39 (`pump(model, frames:)`) | frame-driven | `onCraftSettled` fires synchronously inside `pump` on main, so its `Task { @MainActor }` is enqueued before the same frame's RunLoop run |
| GameModelDisplayState:42 (`pumpFrames`) | frame-driven | only called inside limit-bounded loops |
| GameModelTitleScreen:1245 (`pumpFrames`) | frame-driven | inside limit-bounded loops (:1255, :2359); observation windows after synchronous actions, where nothing should happen (:1518, :1644, :1689, :1712, :1737, :2012); settle windows after an awaited fulfillment (:1334, :1800) |
| MetalRenderer:59, :176, :368, :519, :555, :687; LightingFrameRing:220, :274; AudioEngineMixer:262; MusicStream:86 | timing assertion, out of scope | a fixed sleep, not a wait for an event |
| AudioEngine:244, :246, :251 (`settle`; matched by neither grep) | timing window, out of scope | fixed audio windows; the event wait around them is `awaitSignal` (:226), on `hostTestHangLimit` |
| AudioEngine:200; AudioEngineOcclusion:26; GameModelDisplayState:88; GameModelMusic:70; GameModelSandbox:546, :615; GameModelTitleScreen:794, :1798, :1817; LevelCompleteTransition:697, :878 | not a loop | the word `while` in a comment or assertion message |

### Forced failures

Temporary edits, since reverted: `hostTestHangLimit = 5`, `drawn = nil` after
`renderer.draw(in: view)` in the camera loop, and `+ 1` on the helper's
`request`. Line numbers below are from that temporary state.

```
MetalRendererTests.swift:467: error: -[AppleHostTests.MetalRendererTests testExitBandMarkerInFollowCameraRunLiesUnderTheHUD] : XCTUnwrap failed: expected non-nil value of type "FixtureViewport" - follow camera never settled on a drawn frame within 5 s
Test Case '-[AppleHostTests.MetalRendererTests testExitBandMarkerInFollowCameraRunLiesUnderTheHUD]' failed (7.019 seconds).
PlayerStatusFlagsProductionTests.swift:130: error: -[AppleHostTests.PlayerStatusFlagsProductionTests testGameModelDisplayStateMapsAllFourStatuses] : failed - run start 2 never applied within 5 s (1 applied)
Test Case '-[AppleHostTests.PlayerStatusFlagsProductionTests testGameModelDisplayStateMapsAllFourStatuses]' failed (5.156 seconds).
```

### Verification

After the revert, `MetalRendererTests` (15), `PlayerStatusFlagsProductionTests`
(6) and `GameModelTitleScreenTests` (41) passed: 62 tests, 0 failures, Release,
not parallel. `scripts/warning-gate.py` on the two hosted build logs passed
with one baselined warning.
`scripts/checks.sh <worktree> --quick` passed (3182 XCTest, 45 skipped; 31
Swift Testing). That run was not gated: the `NOIRPX_WARNING_GATE=1` form, with
its macOS and iOS app builds, was refused by the pass's permissions and is left
to `merge-goal.sh`, which sets the gate and does not deliver if it fails.

### Limits

- The `stop()` semaphore wait behind the new barrier has no bound of its own;
  only the XCTest per-test allowance that `checks.sh --full` sets (1800 s) ends
  it, without a message of its own. Bounding it needs `AppleHost/` changes,
  which this goal excludes.
- The `CraftingDelivery:39` disposition comes from reading the code, not from a
  run.
- Visual check and showcase scenario: not applicable, tests only.

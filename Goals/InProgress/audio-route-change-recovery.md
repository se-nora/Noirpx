---
id: audio-route-change-recovery
title: Recover audio after route and engine configuration changes
status: inprogress
priority: 25
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [audio, host]
runner: claude
---

## Why

`AppleHost/AudioEngine.swift` sets the iOS session category and recovers from
interruptions and app deactivation, but nothing observes
`AVAudioSession.routeChangeNotification` or
`AVAudioEngineConfigurationChange`. When the output hardware changes
(headphones plugged or unplugged, a Bluetooth device connecting, the macOS
default output switching), `AVAudioEngine` stops itself and posts the
configuration change; with no observer the engine stays stopped and the game
is silent until the next interruption or relaunch.

## Scope

**`AppleHost/AudioEngine.swift`**, lifecycle section:

- Observe `AVAudioEngineConfigurationChange` for the engine's own
  `AVAudioEngine` instance on macOS and iOS, registered once together with
  the existing lifecycle observers and removed with them.
- On iOS also observe `AVAudioSession.routeChangeNotification`. For the
  reasons `.oldDeviceUnavailable`, `.newDeviceAvailable` and `.override`,
  reactivate the session and recover; other reasons are ignored.
- Recovery is one function on `audioQueue`, shared with
  `handleInterruptionEnded`: stop the engine, start it, then
  `restartPlayersAfterEngineRestart()` so looping music resumes on the current
  biome. Recovery does nothing when the mode is not `.real`, while an
  interruption is active, or while the app is inactive on macOS (the existing
  resume paths own those cases). Two notifications for one hardware change
  cause one effective restart, not two overlapping ones.
- A failed `engine.start()` is logged once with the error and leaves the
  engine stopped; the next configuration change or activation tries again.
- Internal test entry points next to `handleInterruptionBegan()` /
  `handleInterruptionEnded(shouldResume:)`:
  `handleEngineConfigurationChange()` and, on iOS,
  `handleRouteChange(reason:)`.

**Tests**: additions to `AppleHostTests/AudioEngineTests.swift`, following
the interruption tests there (they skip with `XCTSkipUnless` when no output
device exists).

**Docs**: the audio part of `docs/interfaces/host-and-input.md` gains a short
present-tense paragraph on engine lifecycle: which notifications are observed
and the recovery rule.

**Non-goals**: changing the session category or options, interruption
handling, spatial rendering, ducking, choosing an output device, input
routes.

## Acceptance

- Posting `AVAudioEngineConfigurationChange` for the engine's
  `AVAudioEngine` after it was stopped leaves `isEngineRunningForTesting`
  true, and biome music that was playing before is playing again (asserted
  the way the interruption tests assert it).
- Calling `handleEngineConfigurationChange()` five times in a row leaves one
  set of music players and one observer registration: player and observer
  counts equal the counts before the calls.
- In `.skipped` and `.disabled` modes the handlers do nothing and do not
  start the engine.
- A configuration change during an active interruption does not start the
  engine; ending the interruption does.
- iOS (compile-checked with `scripts/checks.sh <worktree> --ios`; runtime
  behaviour reported as unverified unless a simulator test run is available): `handleRouteChange(reason: .oldDeviceUnavailable)` recovers,
  `handleRouteChange(reason: .categoryChange)` does nothing.
- All existing audio tests pass unmodified.
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' test
  -only-testing:AppleHostTests/AudioEngineTests
  -only-testing:AppleHostTests/AudioEngineMusicLayersTests` passes, and
  `scripts/checks.sh <worktree> --full` passes.
- macOS app launch: switching the system output device while the game plays
  keeps sound, or the check is reported as unverified. Behaviour on a physical
  iPhone is reported as unverified.
- No showcase scenario: the change is audio lifecycle only. Say so in
  `## Result`.

## Result

`AudioEngine` now recovers from output configuration and route changes.
It observes `AVAudioEngineConfigurationChange` for its own engine on macOS
and iOS, and on iOS also `AVAudioSession.routeChangeNotification` for
`oldDeviceUnavailable`, `newDeviceAvailable` and `override` only. All
recovery goes through one `restartEngine()` on `audioQueue`, which
interruption-end also uses. A change restarts only an engine that is not
running, and does nothing while interrupted, before the graph is configured,
or outside `.real` mode. Observer tokens are kept in `lifecycleObservers` and
each is removed in `deinit`. `docs/interfaces/host-and-input.md` has an
"Engine lifecycle" paragraph.

Behaviour changes: a failed start, the first one included, no longer
silences the engine for the session. The next configuration change, route
change or interruption end retries it and replays the last requested music
cue and ambience bed from silence. Sounds drained while the engine is stopped
are dropped and do not trigger a restart.

Evidence: 8 new `AudioEngineTests` (existing tests untouched; skip-list
count for `AudioEngineTests.swift` 1 to 2 for one new skip helper); 55 hosted
tests (AudioEngineTests 16, MusicLayers 8, AmbienceBed 31) pass, 0 skipped;
`NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 with the warning
gate passing on mac-debug, ios-simulator and package-release; the `--ios`
app build has 0 warnings; Release headless launch reached the title screen
and stayed up. Code reviews APPROVE, QA PASS-WITH-UNVERIFIED, PO ACCEPT.
`checks --full` is the delivery gate run by `merge-goal.sh`.

No showcase scenario: the change is host audio lifecycle only, and
CaptureComparison has no output device to show it with.

Unverified: a real output-device switch on macOS; a physical iPhone; the iOS
runtime of the route-reason filter and session reactivation (criterion is
compile-checked only, no test calls `handleRouteChange`); assumption that a
failed `start()` posts no configuration-change notification (so no retry
loop); observer removal in `deinit` (review only); a real
`AVAudioEngine.start()` failure (a test seam stands in); "failed start is
logged once" (the failure counter is asserted, no test reads the log line);
iOS sounds drained during an interruption are now dropped (believed
inaudible, not observed); the `--ios` run exited 1 only on three debug-build
SimulationCore timing and allocation tests this diff does not touch
(`HeadlessWatchdogTests/testFiveThousandTicksIdleCaveCompletes`,
`PlayerStatusAllocationTests/testAdvancePlayerStatusesDoesNotAllocate`,
`PlayerStatusConsequenceTests/testWaterContactStepDoesNotAllocate`), not
checked on main.

Follow-up ideas: run `AppleHostTests/AudioEngine*` on the iOS simulator in
`checks.sh --ios`; check the three SimulationCore debug tests on main.

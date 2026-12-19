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

---
id: app-swift-6-language-mode
title: Build the app and its tests in Swift 6 language mode
status: todo
priority: 40
track: platform
depends: []
blocked-by: []
areas: [app-host, host, renderer, simulation-worker]
runner: claude
complexity: 5
---

## Why

The Swift package already builds in Swift 6 language mode (tools 6.2 default), but `Noirpx.xcodeproj` sets
`SWIFT_VERSION = 5.0` in all six target configurations: app, `AppleHostTests` and `iOSDeviceTests`, Debug and Release.
The app is where the main thread, simulation worker, audio queues and Metal completion threads meet, so it is the part
that gains most from data races being compile errors.

Measured on 2026-12-28 at ab9ee6fb5 with Swift 6.4.4: `swiftc -swift-version 6 -emit-sil` over each target's sources,
Debug flags, macOS and iOS Simulator SDKs. It was not an `xcodebuild` build, and fixing these may reveal more.

- App, 6 distinct errors (5 per platform):
  - `GameModel.swift:1127`: the nonisolated `deinit` reads the non-Sendable `simulationWorker`.
  - `MetalRenderer.swift:292` and `:302`: `hitTest` and `sliderDrag` send `self` into `MainActor.assumeIsolated`.
  - `MetalRenderer.swift:1266`: `report` sends `onError` to the main queue.
  - `SliderAccessibility_macOS.swift:45`: `step` sends `self` into `MainActor.assumeIsolated`.
  - `MetalAccessibilityOverlay.swift:80` (iOS): `update` sends `dispatch`.
- App warnings, which this project treats as errors: `SimulationWorker.swift:254` (the thread closure captures the
  non-Sendable worker) and `MetalAccessibilityOverlay.swift:80-83` (iOS, main-actor calls from a nonisolated context).
- `AppleHostTests`: 7 errors, all sending an `MTLCommandBuffer` (`MetalRendererTests` 5, `HeadlessHostTests` 1,
  `WitchMetalTests` 1), and 30 main-actor isolation warnings in 7 files, mostly `tempDir` use in set-up and tear-down.
- `iOSDeviceTests`: none.

## Scope

- Set `SWIFT_VERSION = 6.0` in all six configurations and fix every resulting error and warning.
- Prefer stating the real isolation: mark code that only runs on the main thread `@MainActor`, make closure types
  `@Sendable` or `@MainActor`, and pass Sendable values across threads.
- Use `@unchecked Sendable`, `nonisolated(unsafe)` or `@preconcurrency` only where a lock or a documented hand-off
  already makes the access safe, with a comment naming it. List each new use in `## Result`. `AppleHost` has 20
  `@unchecked Sendable` and 1 `nonisolated(unsafe)` lines today.
- Check callbacks that arrive off the main thread. Swift 6 mode adds runtime isolation checks, so a closure that
  inherits `@MainActor` but is called on another thread traps instead of racing silently. Cover Metal completion
  handlers, `AVAudioPlayerNode.scheduleBuffer`, the audio lifecycle notifications, the simulation thread, and the
  `NSEvent` and notification observers.
- `GameModel.deinit` must still stop the worker and wait for its thread to exit; do not move the stop into a `Task`.
  Check that `isolated deinit` is available at the macOS 15.0 and iOS 18.0 minimums before using it.
- Update the language-mode statements in `README.md` and `PLAN.md`, and README's tools version (it says 6.0; the
  manifest says 6.2).

Out of scope: raising the OS minimums, `@Observable`, replacing `NSLock` or Dispatch with actors, removing existing
`@unchecked Sendable`, the default-isolation build setting, moving shaders to `.metal` files, and any change to
gameplay, rendering, audio or tick timing.

## Acceptance

- No `SWIFT_VERSION = 5.0` remains in `Noirpx.xcodeproj`.
- The macOS app with its tests and the iOS Simulator app build in Debug with no errors or new warnings, and
  `Tests/WarningBaseline.txt` gains no entry. A Release build of the app for macOS and an `iOSDeviceTests` build without
  signing also succeed; no physical device is needed.
- All existing tests pass, with changes to tests limited to isolation and Sendable fixes: no assertion is weakened,
  skipped or removed.
- A test shows that releasing a `GameModel` still ends its simulation thread; name the existing test if there is one.
- The macOS app, launched muted, goes from the title into a run, uses the HUD by click and slider, pauses, saves and
  quits without an isolation trap. The iOS app starts a run in the Simulator without one.
- Audio callbacks are exercised too: sounds finish playing and an engine configuration change is handled without a trap,
  by test or by a run whose log is in the QA evidence.
- Scenario fingerprints are unchanged.
- `## Result` lists each new `@unchecked Sendable`, `nonisolated(unsafe)` and `@preconcurrency` with its reason, and
  any real race found.

No showcase scenario: this is a refactor with no visible change.

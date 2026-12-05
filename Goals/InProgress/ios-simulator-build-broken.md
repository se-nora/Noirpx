---
id: ios-simulator-build-broken
title: Make the iOS Simulator build compile again
status: inprogress
priority: 2
complexity: 2
track: noita
depends: []
blocked-by: []
areas: [app-host]
---

## Why

On `main` at 0.192.1, `xcodebuild -scheme Noirpx -destination
'generic/platform=iOS Simulator' build` fails. The macOS build succeeds, so
iOS-only code is no longer compiled by routine checks and has drifted:

- `AppleHost/InputMetalView_iOS.swift:44`: `super.init(frame:)` is not a
  designated initializer of `MTKView` (it is `init(frame:device:)`).
- `AppleHost/InputMetalView_iOS.swift:227`: `InputMetalView()` misses the
  `frame` argument of the custom initializer.
- `AppleHost/InputMetalView_iOS.swift:266`: an optional `CellPosition?` is
  passed where `CellPosition` is required.
- `AppleHost/ChunkAtlas.swift:91`: `MTLTexture` has no
  `makePurgeableState`; the API is `setPurgeableState(_:)`.

## Scope

- Fix these compile errors at their cause, keeping iOS behavior as designed.
- Add the iOS Simulator build to the routine build checks (the delivery
  `--checks full` or the documented build steps) so iOS-only code cannot
  silently break again.
- Non-goals: on-device validation; touch control redesign.

## Acceptance

- [ ] `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`
      succeeds
- [ ] The iOS Simulator build is part of the documented routine checks
- [ ] The app launches to the title screen in the iOS Simulator
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds

---
id: settings-store
title: Settings persistence store (UserDefaults)
status: inprogress
priority: 1
track: noita
depends: []
blocked-by: []
areas: [app-host]
group: pause-settings-menu
---

## Why

Settings must persist across launches and be applied on launch. `AudioRouter` already persists volumes/mute via `UserDefaultsStorage`, and `GameModel.init` already mirrors persisted audio state. What's missing: a unified settings store for non-audio settings (graphics vsync/FPS cap, controls, accessibility) and a single place to read/write all settings. Serves the settings-audio slice and the applied-on-launch requirement.

## Scope

**Changes:**
- `AppleHost/SettingsStore.swift` (new): `SettingsStore` struct holding audio (delegates to AudioRouter), graphics (vsync, fpsCap, pixelLook), controls (remap map), accessibility (textScale, reducedMotion, highContrast, colorblindMode); persists all to UserDefaults; `apply(on:)` writes values to GameModel/AudioRouter/MetalRenderer
- `AppleHost/GameModel.swift`: expose `settingsStore` or apply graphics settings (vsync → MetalRenderer, fps cap)
- `Tests/AppleHostTests/SettingsStoreTests.swift` — round-trip persistence, defaults, apply-on-launch, audio delegation

**Non-goals:**
- Settings UI (settings-screen-ui)
- Graphics implementation in MetalRenderer beyond vsync flag (future graphics goal)

## Acceptance

- [ ] `SettingsStore` round-trips all values through UserDefaults
- [ ] Default values when no persisted state (fresh install)
- [ ] `apply(on:)` writes audio volumes to AudioRouter and graphics flags to MetalRenderer
- [ ] Applied on launch (GameModel.init reads persisted audio; matches existing mirror behavior)
- [ ] `swift test --parallel -c release` passes
## Result

**Merge summary:** `settings-store` (Settings persistence store, UserDefaults) merged via `merge-goal.sh` from branch `agent/settings-store` (worktree `/Users/nora/Noirpx-worktrees/settings-store`).

**Files changed:**
- `AppleHost/SettingsStore.swift` (new) — unified settings store with `SettingsStorage` protocol, `GraphicsSettingsSink`, `UserDefaultsSettingsStorage`/`InMemorySettingsStorage`/`SharedInMemorySettingsStorage`, graphics/controls/accessibility persistence, audio delegation to `AudioRouter`, `@MainActor apply(on:)`
- `AppleHostTests/SettingsStoreTests.swift` (new) — 10 tests: roundTripPersistence, defaultsOnFreshInstall, applyCallsSink, applyWithNilSinkDoesNotTouchSink, inMemoryStorageNilCheck, clamping, audioDelegationRoundTrip, settingsNamespaceNonCollision, launchAppliesGraphics (drives MetalRenderer.setGameModel test seam), testInitClampsReadValues
- `AppleHost/GameModel.swift` — `let settingsStore: SettingsStore`, injectable `init(settingsStorage:)`, store created after `audioRouter`, `apply(on: nil)` after audio mirror (lines 438-442)
- `AppleHost/MetalRenderer.swift` — `_vsyncEnabled`/`_fpsCap` flags, `@MainActor setVsync`/`setFPSCap` (clamped 30...240), `@MainActor setGameModel(_:seed:graphicsSink:)` test seam, `draw()` sets `view.preferredFramesPerSecond = _vsyncEnabled ? _fpsCap : 120`, `@MainActor extension MetalRenderer: GraphicsSettingsSink`
- `Noirpx.xcodeproj/project.pbxproj` — target membership for two new files (Sources phases); MARKETING_VERSION untouched

**Verification evidence:**
- `xcodebuild test ... -only-testing:AppleHostTests/SettingsStoreTests` — all 10 tests pass
- `xcodebuild test ... -only-testing:AppleHostTests` — full AppleHostTests suite passes
- `xcodebuild build ... -configuration Release ... build` — ** BUILD SUCCEEDED **
- `swift test --parallel -c release` — 24 tests in 2 suites pass (regression gate)
- `plutil -lint Noirpx.xcodeproj/project.pbxproj` — OK

**Unverified dimensions (documented in spec as manual-only):**
- `draw()` vsync=false → `preferredFramesPerSecond = 120` mapping (requires live MTKView run loop; test uses fake sink + XCTSkip)
- Manual launch observation: `GameModel.settingsStore` exposure and first-draw `preferredFramesPerSecond` value

**Status:** Accepted by QA with limits (automated acceptance criteria fully satisfied).


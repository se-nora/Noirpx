---
id: pause-host-integration
title: Pause toggle, input skip, and action dispatch
status: inprogress
priority: 2
track: noita
depends: [pause-worker-flag, pause-overlay-hud]
blocked-by: []
areas: [app-host]
group: pause-settings-menu
---

## Why

The pause overlay is invisible to the game unless the host wires it: Escape/iOS trigger toggles pause, hit-test action tags dispatch to Resume/Restart/New Run/etc., and input stops flowing to the simulation while paused. Today hitTest returns tags that are only logged, never acted on. Serves the pause-overlay slice.

## Scope

**Changes:**
- `AppleHost/MetalSurface.swift`: thread `onActionTag: (DisplayActionTag) -> Void` through to input view (call it when hitTest returns a tag)
- `AppleHost/InputMetalView_macOS.swift` / `InputMetalView_iOS.swift`: on hitTest tag, call `onActionTag?(tag)` instead of print+return
- `AppleHost/GameModel.swift`: `@Published var isPaused`; `pause()`/`resume()` forward to worker; while paused, `update(at:)` skips writing input to the worker and clears held input; handle action tags (resume→pause false, restart→restart(), newRun→newRun(), settings→open settings screen, saveQuit/quitMenu→disabled placeholder)
- `AppleHost/HostView.swift`: pass pauseOpen to MetalSurface / GameUI display state; wire macOS Escape (onKeyboard) and iOS pause button to toggle pause; replace onHitTest stub with dispatch
- `Sources/GamePresentation/DisplayListState.swift`: pauseOpen consumed by HUDLayout
- Tests: `Tests/AppleHostTests/PauseIntegrationTests.swift` — Escape toggles isPaused; pause skips worker input; action tags dispatch correctly

**Non-goals:**
- Settings screen UI (settings-screen-ui)
- Save & Quit / Quit to Menu real behavior (run-save-resume, main-menu-title-screen)

## Acceptance

- [ ] macOS Escape toggles `GameModel.isPaused`; simulation worker stops ticking while paused
- [ ] iOS pause button toggles pause (trigger TBD by PO — see parent Why)
- [ ] Hit-test on Resume/Restart/New Run buttons dispatches the correct GameModel action
- [ ] While paused, `update(at:)` does not write input payload to the worker
- [ ] Save&Quit and Quit to Menu are present but no-op (disabled) until dependent goals land
- [ ] `swift test --parallel -c release` passes; `xcodebuild` macOS Debug build succeeds
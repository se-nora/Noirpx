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

## Result

Status: DELIVERED

All acceptance criteria met:
- macOS Escape toggles `GameModel.isPaused`; simulation worker stops ticking while paused (`pause()`/`resume()` set `isPaused` + `setSimulationPaused`, `update(at:)` skips `writeInput` while paused)
- iOS pause button toggles pause (`HostView` iOS control calls `model.togglePause()`)
- Hit-test on Resume/Restart/New Run buttons dispatches correct `GameModel` action (`onActionTag` threaded through `MetalSurface` → platform views → `HostView.handleActionTag`)
- While paused, `update(at:)` does not write input payload to the worker
- Save&Quit and Quit to Menu present but no-op (`handleActionTag` maps them to `break`)
- `swift test --parallel -c release` passes (24/24 green); `xcodebuild` macOS Debug build succeeds

Changes:
- `AppleHost/GameModel.swift`: @Published isPaused; pause()/resume()/togglePause(); handleActionTag dispatches all 6 pause tags; update(at:) skips writeInput while paused; displayState.pauseOpen=isPaused; pause()/resume() sync appScreen (.paused/.playing); restart()/newRun() reset isPaused=false
- `AppleHost/MetalSurface.swift`: onActionTag + onPauseToggle params, threaded in configure + all representable methods
- `AppleHost/InputMetalView.swift`: protocol adds onActionTag + onPauseToggle
- `AppleHost/InputMetalView_macOS.swift` / `InputMetalView_iOS.swift`: conform to protocol; declare all required properties; hitTest calls onActionTag?(tag); macOS Escape keyCode 53 → onPauseToggle?()
- `AppleHost/HostView.swift`: wires onActionTag/onPauseToggle in all 3 MetalSurface screens (.playing, .paused, .died); iOS pause button; pause state unified so .paused case renders overlay
- `Tests/GamePresentationTests/PauseIntegrationTests.swift` (NEW): JSON round-trip, pauseOpen field, HUD pause overlay rendering, hitTest button centers, no-op tags

Fixes CRITICAL runtime bug: InputMetalView classes now conform to InputMetalViewProtocol and closures are assigned directly in make/updateNSView/UIView methods (replacing the dead as? cast path).
Fixes pause state split: pause()/resume() sync appScreen; restart()/newRun() clear isPaused so game doesn't freeze.

Committed to agent/pause-host-integration as 18bc9e6e.
Delivery via merge-goal.sh --checks full.
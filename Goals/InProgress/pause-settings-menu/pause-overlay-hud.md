---
id: pause-overlay-hud
title: Pause overlay HUD component tree
status: inprogress
priority: 1
track: noita
depends: []
blocked-by: []
areas: [ui]
group: pause-settings-menu
---

## Why

The pause overlay needs a Metal HUD visual: semi-transparent full-screen panel with buttons. `GameUI`/`HUDLayout` primitives (panels, text, buttons via hit regions) exist but there is no overlay container, modal focus behavior, or pause action tags. Serves the pause-overlay slice.

## Scope

**Changes:**
- `Sources/GamePresentation/DisplayList.swift`: add pause action tags to `DisplayActionTag` (.pauseResume, .pauseSettings, .pauseRestart, .pauseNewRun, .pauseSaveQuit, .pauseQuitMenu) + jsonString/from(json:) support
- `Sources/GamePresentation/DisplayListState.swift`: add `pauseOpen: Bool` field
- `Sources/GamePresentation/HUDLayout.swift`: add `pauseOverlay(width:height:state:)` builder — semi-transparent panel + centered buttons (Resume, Settings, Save&Quit, Restart, New Run, Quit to Menu) with hit regions
- `Sources/GamePresentation/GameUI.swift` (or HUDLayout.gameUI): append pause overlay to display list when `pauseOpen`; overlay consumes hit-test (topmost)
- `Tests/GamePresentationTests/PauseOverlayTests.swift` — display list contains panel + buttons with correct action tags at expected positions; hitTest returns tags; overlay not present when pauseOpen=false

**Non-goals:**
- Pause state / toggle (pause-worker-flag, pause-host-integration)
- Action dispatch to host (pause-host-integration)
- Settings screen content (settings-screen-ui)

## Acceptance

- [ ] `pauseOverlay()` returns a DisplayList with panel background + 6 button hit regions
- [ ] Hit regions carry pause action tags; `DisplayList.hitTest` returns them at button centers
- [ ] Overlay buttons render above HUD (appended last in display list)
- [ ] `pauseOpen=false` produces no pause overlay items
- [ ] `swift test --parallel -c release` passes
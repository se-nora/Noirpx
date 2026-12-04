---
id: title-death-return
title: Death summary buttons return to title screen
status: inprogress
priority: 6
track: noita
depends: [app-screen-state-machine]
blocked-by: []
areas: [ui]
group: main-menu-title-screen
---

## Why

Currently the death summary overlay (in `HUDLayout.summaryOverlay`) has Restart and New Run buttons that directly restart or start a new run. Per PO decision, these should instead return to the title screen, where the player can choose New Run, Continue, etc. This gives a clean "home" state after death, consistent with roguelike conventions.

## Scope

**Changes:**
- `Sources/GamePresentation/DisplayList.swift`: Add death summary action tags:
  - `.deathToTitle` — return to title screen
  - (Keep `.restart` and `.newRun` for other contexts if needed, but death summary uses `.deathToTitle`)
- `Sources/GamePresentation/HUDLayout.swift`: Modify `summaryOverlay(width:height:state:)`:
  - Replace Restart button with "Return to Title" (or keep both: "Title" + "New Run")
  - Replace New Run button with "New Run" that goes to title screen (which then shows seed entry)
  - Buttons carry `.deathToTitle` and `.titleNewRun` (or new `.deathNewRunViaTitle`) tags
- `AppleHost/GameModel.swift`: Handle `.deathToTitle` → `currentScreen = .title`

**Non-goals:**
- Death summary content/stats (already works)
- Title screen UI (title-screen-hud)
- Direct restart from death (removed per PO decision)

## Acceptance

- [ ] Death summary shows "Return to Title" button (not "Restart")
- [ ] Death summary shows "New Run" button that goes to title screen
- [ ] Both buttons navigate to `AppScreen.title`
- [ ] Title screen then offers New Run (seed entry) and Continue
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
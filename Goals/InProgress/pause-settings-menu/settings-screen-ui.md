---
id: settings-screen-ui
title: Settings screen UI with tabs
status: inprogress
priority: 2
track: noita
depends: [pause-host-integration, settings-store]
blocked-by: []
areas: [ui]
group: pause-settings-menu
---

## Why

The settings screen is the second half of the pause menu: Audio (real sliders), Graphics/Controls/Accessibility (stubs for future goals). It pushes from the pause overlay Settings button. `GameUI` components support panels/buttons; sliders and tabs need new component support. Serves the settings slice.

## Scope

**Changes:**
- `Sources/GamePresentation/HUDLayout.swift`: add `settingsScreen(width:height:state:)` builder — tab bar (Audio/Graphics/Controls/Accessibility), content area; Audio tab has master/sfx/music/mute sliders + hit regions; other tabs are labeled stubs
- `Sources/GamePresentation/UIComponent.swift` (or new SliderComponent.swift): slider component (track + thumb) with hit region and drag feedback via state
- `Sources/GamePresentation/DisplayListState.swift`: add `settingsOpen: Bool`, `settingsTab: SettingsTab`, volume values (or read from GameModel via state)
- `AppleHost/GameModel.swift`: publish settings-backed volumes for UI binding; `openSettings()`/`closeSettings()`
- `AppleHost/HostView.swift`: pause overlay Settings button opens settings screen; settings screen replaces pause overlay visually
- `Tests/GamePresentationTests/SettingsScreenTests.swift` — tab bar + sliders present with hit regions; Audio tab sliders return correct tags; stub tabs render

**Non-goals:**
- Graphics/Controls/Accessibility real behavior (future goals)
- Slider drag gesture handling on iOS (touch) — hit regions only in this slice

## Acceptance

- [ ] Settings screen renders tab bar + 4 tabs; Audio tab shows master/sfx/music/mute sliders
- [ ] Slider hit regions return volume action tags at expected positions
- [ ] Graphics/Controls/Accessibility tabs render as labeled stubs
- [ ] Settings screen opens from pause Settings button
- [ ] `swift test --parallel -c release` passes
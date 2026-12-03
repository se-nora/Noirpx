---
id: accessibility-settings-ui
title: Accessibility settings screen controls
status: inprogress
priority: 3
track: noita
depends: [settings-screen-ui, settings-store]
blocked-by: []
areas: [ui]
group: accessibility-options
---

## Why

The Accessibility tab in the settings screen is currently a stub (from settings-screen-ui). It needs real controls: colorblind mode selector, text scale slider, reduced motion toggle. These write to `SettingsStore` and trigger renderer updates. Builds on the settings screen infrastructure from pause-settings-menu.

## Scope

**Changes:**
- `Sources/GamePresentation/HUDLayout.swift`: Accessibility tab content — colorblind mode selector (Off/Protanopia/Deuteranopia/Tritanopia/Achromatopsia), text scale slider (0.75x–2.0x), reduced motion toggle, each with hit regions
- `AppleHost/GameModel.swift`: bind accessibility settings to DisplayListState for UI reflection
- `Tests/GamePresentationTests/AccessibilitySettingsTests.swift` — tab renders correct controls; toggles/sliders return expected action tags; settings values update

**Non-goals:**
- Renderer application of settings (handled by accessibility-renderer)
- Slider drag gesture on iOS touch (hit regions only)

## Acceptance

- [ ] Accessibility tab renders colorblind selector, text scale slider, reduced motion toggle
- [ ] Control hit regions return expected action tags
- [ ] Changing controls updates SettingsStore values
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds

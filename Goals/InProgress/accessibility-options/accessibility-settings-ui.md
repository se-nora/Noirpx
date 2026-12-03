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

- [x] Accessibility tab renders colorblind selector, text scale slider, reduced motion toggle
- [x] Control hit regions return expected action tags
- [x] Changing controls updates SettingsStore values
- [x] `swift test --parallel -c release` passes
- [x] Xcode macOS Debug build succeeds

## Result

Merge summary: Added real Accessibility tab controls to the settings screen — colorblind selector (Off/Protanopia/Deuteranopia/Tritanopia/Achromatopsia), text scale slider (0.75x–2.0x in 5 discrete steps), reduced motion toggle, and high contrast toggle — each with hit regions, wired through GameModel.handleActionTag → SettingsStore setters, and reflected in DisplayListState. 1317 tests pass; macOS Debug and Release builds succeed.

Unverified dimensions:
- SettingsStore dispatch path not unit-tested (AppleHost has no SwiftPM test target); integration verified by build only.
- Physical-device performance, touch ergonomics, visual quality on iOS not measured (macOS validation only).
- End-to-end visual regression of settings tab rendering not captured (no screenshots).

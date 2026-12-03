---
id: accessibility-renderer
title: Accessibility rendering: colorblind modes, text scale, reduced motion
status: inprogress
priority: 3
track: noita
depends: [settings-store]
blocked-by: []
areas: [renderer, metal, ui]
group: accessibility-options
---

## Why

Accessibility rendering requires changes to the Metal fragment shader (colorblind palette swaps), GameUI/HUDLayout (text scale), and HUD animations (reduced motion). These read persisted accessibility settings from `SettingsStore` and apply them at render time. The simulation core is untouched. M6 milestone lists accessibility as a deliverable; iOS App Store requires it.

## Scope

**Changes:**
- `Sources/GamePresentation/Colorblind.swift` (new): CVD simulation matrices (protanopia, deuteranopia, tritanopia, achromatopsia) as ABGR UInt32 palette transforms over `FixturePixels` palettes
- `AppleHost/MetalRenderer.swift`: fragment shader applies the active colorblind matrix when sampling material palettes; reads `colorblindMode` from GameModel/settings
- `Sources/GamePresentation/GameUI.swift`: `scale` and `fontSize` derived from `textScale` setting (0.75x, 1.0x, 1.25x, 1.5x, 2.0x)
- `Sources/GamePresentation/HUDLayout.swift`: respect `reducedMotion` for HUD transitions/animations (instant state changes instead of fades)
- `AppleHost/GameModel.swift`: publish accessibility settings for renderer consumption
- `Tests/GamePresentationTests/ColorblindTests.swift` — matrix transforms produce expected palette values
- `Tests/GamePresentationTests/AccessibilityRendererTests.swift` — text scale applies to GameUI fontSize; reduced motion disables animations

**Non-goals:**
- Colorblind palette preview swatch in settings UI (handled by accessibility-settings-ui)
- VoiceOver labels (handled by accessibility-voiceover)
- Input remap (handled by binding-store)

## Acceptance

- [ ] Four CVD matrices (protanopia, deuteranopia, tritanopia, achromatopsia) transform palettes correctly
- [ ] MetalRenderer applies colorblind matrix when `colorblindMode` is set
- [ ] GameUI scale/fontSize scale with `textScale` (5 steps: 0.75x, 1.0x, 1.25x, 1.5x, 2.0x)
- [ ] HUDLayout honors `reducedMotion` (instant transitions, no fade animations)
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds

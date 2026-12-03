---
id: accessibility-options
title: Accessibility options (colorblind, text scale, reduced motion, remap)
status: planning
priority: 5
track: noita
depends: [pause-settings-menu]
blocked-by: []
areas: [app-host, ui]
---

## Why

M6 milestone explicitly lists "accessibility" as a deliverable. iOS requires accessibility support for App Store. Colorblind modes, scalable text, reduced motion, and full input remap are baseline. Builds on settings screen from pause-settings-menu.

## Scope

**Colorblind modes (shader + palette swaps):**
- Protanopia, Deuteranopia, Tritanopia, Achromatopsia
- Implemented in MetalRenderer fragment shader: apply CVD simulation matrix to material palettes
- Toggle in Settings → Accessibility → Colorblind Mode
- Persisted to UserDefaults

**Text scale:**
- Global UI scale factor (0.75x, 1.0x, 1.25x, 1.5x, 2.0x)
- Applies to `BitmapFont`, `GameUI` component tree, SwiftUI HUD fallback
- Dynamic Type support on iOS (respects system text size)

**Reduced motion:**
- Disables: camera follow interpolation, particle fade animations, HUD transitions, world map pan zoom
- Instant state changes instead
- Respects iOS `UIAccessibility.isReduceMotionEnabled`

**Input remap (full):**
- macOS: rebind every key in Settings → Controls (A/D/Space/[/]/R/N/etc.)
- iOS: touch control layout editor (drag buttons to reposition)
- Gamepad: standard gamepad mapping + custom
- Persisted to UserDefaults; applied on InputMetalView init

**VoiceOver / screen reader:**
- SwiftUI HUD fallback (`useMetalHUD = false`) with proper accessibility labels
- Metal HUD: expose hit-test tree to accessibility via `UIAccessibilityElement` overlay (deferred)

## Acceptance (first cut)

- [ ] Colorblind modes: 4 CVD simulations in fragment shader; palette preview in settings
- [ ] Text scale: 5 steps; all HUD text scales; iOS Dynamic Type honored
- [ ] Reduced motion: disables camera interpolation, particle fades, HUD animations
- [ ] Full key remap (macOS) + touch layout editor (iOS) + gamepad mapping; persists
- [ ] VoiceOver reads SwiftUI HUD; Metal HUD accessibility stubbed
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
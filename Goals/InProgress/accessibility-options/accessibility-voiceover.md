---
id: accessibility-voiceover
title: VoiceOver / screen reader support
status: inprogress
priority: 4
track: noita
depends: [settings-screen-ui]
blocked-by: []
areas: [ui, app-host]
group: accessibility-options
---

## Why

iOS App Store requires accessibility support. VoiceOver must read HUD elements and settings controls. Metal HUD hit-test tree needs to be exposed to the accessibility layer; SwiftUI HUD fallback needs proper accessibility labels. Reduced motion should also respect the system setting on iOS.

## Scope

**Changes:**
- SwiftUI HUD fallback (`useMetalHUD = false`): accessibility labels on HUD buttons, sliders, status lines
- iOS: respect `UIAccessibility.isReduceMotionEnabled` for reduced motion
- Metal HUD: basic `UIAccessibilityElement` overlay exposing hit-test regions (stubbed for future enhancement)
- `Tests/GamePresentationTests/AccessibilityVoiceOverTests.swift` — accessibility labels present on HUD elements

**Non-goals:**
- Full Metal HUD accessibility tree (deferred to future goal)
- Dynamic Type integration beyond text scale (handled by accessibility-renderer)

## Acceptance

- [ ] SwiftUI HUD fallback has accessibility labels on interactive elements
- [ ] iOS respects system reduce motion setting
- [ ] Metal HUD hit-test regions exposed as accessibility elements (basic)
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds

---
id: accessibility-options
title: Accessibility options (colorblind, text scale, reduced motion, remap)
status: inprogress
priority: 5
track: noita
depends: [pause-settings-menu, accessibility-renderer, accessibility-settings-ui, accessibility-voiceover]
blocked-by: []
areas: [app-host, ui, renderer]
group: accessibility-options
---

## Why

M6 milestone explicitly lists "accessibility" as a deliverable. iOS requires accessibility support for App Store. Colorblind modes, scalable text, reduced motion, and screen-reader support are baseline. Builds on the settings screen from pause-settings-menu and the settings store (textScale, reducedMotion, highContrast, colorblindMode). Input remap is handled by the separate binding-store goal.

## Scope

Delivered by sub-goals:

- `accessibility-renderer`: colorblind CVD simulation in MetalRenderer fragment shader, text scale in GameUI/HUDLayout/BitmapFont, reduced motion in HUD transitions
- `accessibility-settings-ui`: Accessibility tab controls (colorblind selector, text scale slider, reduced motion toggle) in settings screen
- `accessibility-voiceover`: VoiceOver/screen reader labels for SwiftUI HUD fallback and Metal HUD hit-test overlay

**Non-goals:**
- Full input remap UI (handled by binding-store + controls settings goal)
- Gamepad custom mapping UI
- iCloud/cross-device sync

## Acceptance

## Result

- All sub-goals accepted and merged:
  - `accessibility-renderer` -> 0.163.0 (CVD colorblind matrices, text scale, reduced motion)
  - `accessibility-settings-ui` -> 0.167.0 (Accessibility tab controls)
  - `accessibility-voiceover` -> 0.181.0 (VoiceOver labels)
- `swift test --parallel -c release` passed: 0 failures, all test suites green (verified on worktree `/Users/nora/Noirpx-worktrees/accessibility-options`, branch `agent/accessibility-options`).
- Xcode macOS Debug build succeeded: `xcodebuild -scheme Noirpx -configuration Debug` produced `DerivedData/mac/Build/Products/Debug/Noirpx.app`.

This parent goal introduces no new code — it verifies integration of the three merged sub-goals against M6 milestone acceptance criteria.

## Acceptance

- [x] All sub-goals accepted and merged
- [x] `swift test --parallel -c release` passes
- [x] Xcode macOS Debug build succeeds
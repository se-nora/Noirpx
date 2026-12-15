---
id: accessible-adjustable-volume-sliders
title: Make the volume sliders adjustable with VoiceOver
status: inprogress
priority: 3
track: noita
depends: []
blocked-by: []
areas: [app-host, ui, game-presentation]
complexity: 3
runner: claude
---

## Why

The Master, SFX and Music sliders reach VoiceOver as buttons. Activating one sets it to
its middle, so a VoiceOver user cannot choose a volume on iOS or macOS.

## Scope

- Expose each slider's HUD accessibility element as an adjustable slider: the iOS
  `.adjustable` trait with `accessibilityIncrement`/`accessibilityDecrement`, and the
  macOS slider role with increment and decrement actions.
- Each step moves 10 percentage points, clamped to 0..100, dispatched through the
  existing `adjust*Volume` action tags. Value text stays "N%".
- No visual change, no keyboard or gamepad control.

## Acceptance

- A unit test on the shared step logic: increment from 95% gives 100%, decrement from 5%
  gives 0%, and 50% steps to 60% and 40%, for each of the three sliders independently.
- A macOS host test finds each slider's accessibility element with the slider role.
  Performing increment then decrement changes only that slider's model volume by +10
  then -10 points, and the element's value reads the new percentage.
- The iOS accessibility element for each slider has the `.adjustable` trait and
  implements increment and decrement, shown by the diff plus a successful iOS Simulator
  build. Runtime VoiceOver use is stated as unverified unless observed.
- Non-slider HUD controls keep their current accessibility role, shown by the existing
  `AccessibilityVoiceOverTests` passing unmodified.
- `## Result` says no showcase scenario fits (Settings screen).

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

## Result

The Master, SFX and Music sliders are now adjustable for VoiceOver. A pure step
(`AccessibilityElementSpec.adjusted`, +/-10 points, clamped 0..100) turns the slider's
`.adjustable(tag)` trait into the next `adjust*Volume` action tag; the "N%" value text
has one formatter. A shared `reconcile` and a generic `AccessibilityElementSet` decide
between unchanged, update in place and rebuild, so both hosts keep elements stable
and apply the full new spec. iOS: `.adjustable` with `accessibilityIncrement` and
`accessibilityDecrement`. macOS: slider-role `NSAccessibilityElement`s exposed as
children of the game view, with increment and decrement. Non-slider controls keep
their button role. A stepped spec is applied only after the action tag dispatch
succeeded.

Evidence: 91 focused XCTests (step logic, `AccessibilityVoiceOverTests` unmodified,
slider hit tests); 8 macOS host tests (`SliderAccessibilityTests`: slider role, +10 then
-10 on only the chosen slider's model volume, value "60%" then "50%", clamps, fail-closed
dispatch, frame formula); iOS Simulator build succeeded; `checks.sh --quick` passed with
the warning gates clean; headless Release capture of the Settings Audio tab looks
unchanged.

No showcase scenario fits (Settings screen, accessibility only, no visible or
simulation change).

Unverified: runtime VoiceOver on iOS and macOS; focus retention on in-place updates on
iOS; macOS group traversal and real-screen element frames (tests cover only the frame
formula); a before/after pixel comparison against main (the diff touches no rendering
code).

Minor residuals: macOS refresh maps all slider hit regions every frame; the macOS group
has no label; the 95%, 5% and 50% step tests do not assert the spec count themselves;
the iOS overlay is not reset when the display state is nil (existing); the macOS element
frame refreshes only when the spec changes (window-resize edge case). Follow-up
candidates: macOS accessibility for the remaining HUD controls, keyboard or gamepad
slider control.

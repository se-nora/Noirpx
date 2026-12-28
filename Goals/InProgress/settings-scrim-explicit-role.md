---
id: settings-scrim-explicit-role
title: Mark the Settings scrim by role instead of guessing it from geometry
status: inprogress
priority: 70
track: noita
depends: [settings-dismiss]
blocked-by: []
areas: [ui]
runner: claude
complexity: 2
---

## Why

The Settings screen has two `.settingsClose` hit regions: the full-canvas scrim
and the Close button. VoiceOver must show only one Close element, so
`HUDAccessibility` hides the scrim by geometry: a `.settingsClose` region that
wholly contains another one. On a very narrow canvas that guess can misfire,
and a later layout change can break it without any compile error.

## Scope

- The scrim carries its own tag or role that maps to the same close action.
- Remove the containment test from `HUDAccessibility`.
- A scrim click keeps closing Settings.

## Acceptance

- No code infers which region is the scrim from its geometry.
- A test asserts that the scrim has no accessibility element, and that Close
  has exactly one, on every canvas the Settings layout tests use.
- A test asserts that a hit on the scrim still closes Settings.
- Showcase: scenarios render the world, not app menus; state that in
  `## Result`.

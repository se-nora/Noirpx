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

## Result

The Settings scrim has its own action tag, `.settingsScrim`, so
`.settingsClose` belongs to the Close button alone. VoiceOver leaves the scrim
out by that tag, the geometric containment test is gone, and a scrim press
still closes Settings to the title or the pause screen. Appearance and layout
are unchanged.

Showcase: scenarios render the world, not app menus, so none is added.

Checked: focused and quick-mode suites, hosted Settings dispatch and headless
host tests, and a headless Release app (scrim press from title and pause, Close
button, press inside the panel).

Not verified: VoiceOver on a device or simulator (the unit test is the proof),
an iOS Simulator build in this pass, `scripts/headless-smoke.sh`, and a pixel
comparison against `main` (the only layout change is a hit-region tag, which is
not drawn).

Follow-up: `pause-scrim-explicit-role` (the pause overlay has the same fault,
and presses on its panel fall through to resume the run).

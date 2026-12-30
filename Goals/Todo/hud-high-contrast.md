---
id: hud-high-contrast
title: Make the High Contrast switch work
status: todo
priority: 44
complexity: 5
epic: interface
depends: [reduced-motion-takes-effect]
blocked-by: []
areas: [game-presentation, hud, app-host]
runner: claude
---

## Why

High Contrast is saved and shown in the Accessibility tab and changes nothing on
screen. Small grey text on translucent panels over a busy cave is what a player
would try to fix with it, most of all on a phone. Split from
`hud-readability-settings`, which keeps Text Scale.

## Scope

- Add `highContrast` to `PresentationSettings`
  (`reduced-motion-takes-effect`).
- One function over the finished display list, HUD and menus, on the app and
  capture paths: opaque panel fills, a backing for text that has no panel, text at
  least 7:1 against what is behind it, and outlines on controls. Reuse
  `DisplayColor.contrastRatio` (`Sources/GamePresentation/DisplayList.swift`).
- Text and controls do not move or change size.
- Out of scope: world colours, text or HUD size, fonts, screen redesign, the other
  accessibility settings.

## Acceptance

- With it on, every text run of every UI catalog entry has at least 7:1 contrast
  against its backing; a translucent fill is measured over white and over black.
- Selected, unselected and disabled controls stay distinguishable: at least 3:1
  between their fills, or a different outline.
- Layout and hit regions are the same with it on and off.
- With it off, the catalog pictures are identical to today's.
- Toggling it in Settings in a headless session changes the next capture, without
  restarting.
- The UI catalog gains high-contrast entries for the title, pause, settings and
  sanctuary screens and the in-run HUD; their PNGs are in the QA evidence.
  `## Result` says that no showcase scenario fits because scenarios carry no
  settings.

## Result

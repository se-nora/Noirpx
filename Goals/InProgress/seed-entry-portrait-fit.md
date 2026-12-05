---
id: seed-entry-portrait-fit
title: Fit the seed entry screen on narrow portrait HUD canvases
status: inprogress
priority: 3
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [hud]
---

## Why

On a portrait iPhone the seed entry screen (New Run: Hardcore / No
Sanctuary / Pacifist checkboxes, digit keypad, Random and Start) overflows
the HUD canvas. On an iPhone 16 Simulator (393×852 pt, a 235×511 px HUD
canvas) the Random and Start buttons are cut off at the right edge and only
part of their labels shows. `HUDLayout.seedEntryScreen` sizes the keys for
three columns (`keyW`, `gridX`) and then appends the Random/Start column to
the right of them, so the fourth column never fits a narrow canvas; the
vertical stack (title at a quarter height, three checkbox rows, four key
rows) is also taller than some canvases.

## Scope

- Lay out the seed entry screen so every element stays inside the canvas on
  narrow portrait canvases (Random and Start move off the right column when
  four columns do not fit) and on the landscape canvases `HUDCanvas` gives.
- Keep the landscape/macOS layout as it is where it already fits.
- Non-goals: visual redesign of the screen, other menu screens.

## Acceptance

- [ ] A layout test pins that every seed-screen rect lies inside a 235×511
      canvas and inside the landscape canvas sizes the app uses
- [ ] In the iOS Simulator Release build (iPhone 16, portrait) the whole
      seed screen shows, and Random and Start are tappable
- [ ] The macOS Release build's seed screen looks unchanged
- [ ] `swift test` passes

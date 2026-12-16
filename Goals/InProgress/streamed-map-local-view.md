---
id: streamed-map-local-view
title: The streamed map shows explored terrain at a readable scale
status: inprogress
priority: 7
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [hud, ui, app-host]
runner: claude
---

## Why

The streamed world map draws the whole 1024 x 2048-block world fitted to the
canvas, each drawn cell covering at least 6 x 6 blocks
(`StreamedWorldMapOverlay.minimumStep`). One camera view is about 32 x 20 blocks,
so it is about 6 x 4 canvas pixels at landscape size, smaller than the 5 x 5
character marker, and the explored strip behind a descent is hard to read. PLAN.md
pillar 6 (readable presentation) and pillar 4 (descent and run structure: the
player needs to see where the run has been).

## Scope

- `Sources/GamePresentation/StreamedWorldMapOverlay.swift`: a local view, a
  window of blocks centred on the character (clamped to the world), drawn at
  one or more whole canvas pixels per block, built on `StreamedWorldMap`'s
  retained blocks and its `retainedByteCap`; the whole-world view stays. Fog,
  explored runs, spawn and character markers and the legend work in both views.
- A view toggle that does not collide with the map's tap-to-close backdrop:
  `WorldMapComponent` (`Sources/GamePresentation/InGameComponents.swift`)
  inserts a canvas-wide `.toggleWorldMap` hit region, so a new button with a
  new action tag (`DisplayList.swift`, `HUDAccessibility.swift`, and every other
  switch over the action tags, exhaustively) is drawn over the map and its hit
  region is registered after the backdrop region so it wins. The view choice
  lives in `AppleHost/GameModel.swift` beside `showWorldMap`, resets to the
  default for each run (`runGeneration`), and reaches the overlay through
  `DisplayListState` (`streamedWorldMap`, `worldMapOpen`).
- `Sources/HUDRender/UICatalog.swift`: an entry for the local view next to
  `streamed-map`; `scripts/headless-states/`: a script for it;
  `docs/game-states.md` and `docs/interfaces/hud.md` (streamed map section).
- Non-goals: any change to the Cave Run map, the retained data model, POIs,
  biome lines, scrolling or zoom gestures, saving the map.

## Acceptance

- Test: at the UI catalog's landscape and portrait sizes (the sizes in
  `Tests/GamePresentationTests/StreamedWorldMapTests.swift`), one camera view's
  explored area (32 x 20 blocks) covers at least 24 x 16 canvas pixels in the
  local view.
- Test: in both views the display item count stays at or below 33,000 and the
  map's retained storage stays under the existing cap.
- Test: a view toggle press flips the view and a press elsewhere on the map
  still closes it; a new run starts in the default view.
- Test: the Cave Run display list pins are unchanged.
- A new `UICatalog` entry and a headless route state for the local view; a
  Release screenshot after a descent shows a visible explored strip, recorded
  with `goalq.py visual`.

## Result

Written at delivery.

---
id: streamed-map-local-view
title: The streamed map shows explored terrain at a readable scale
status: planning
priority: 6
complexity: 5
track: noita
depends: [world-streaming-run-hud-map]
blocked-by: []
areas: [hud, ui, app-host]
runner: claude
---

## Why

On the whole-world streamed map one camera view is about 6 x 4 canvas pixels at
landscape size, smaller than the character marker, so the explored area is
barely visible. The map marks positions but does not yet show where the player
has been.

## Scope

- A second, closer map scale (a region around the character, or a toggle between
  the whole world and a local view), built on the streamed map's retained data
  and byte cap. Markers and legend as today; the existing map control cycles or
  toggles the views.
- Non-goals: any change to the Cave Run map.

## Acceptance

- Test: at the UI catalog's landscape and portrait sizes, one camera view's
  explored area covers at least 24 x 16 canvas pixels in the local view.
- Test: the local view's display item count stays at or below 33,000, and the
  map's retained storage stays under the existing cap.
- Test: the Cave Run display list pins are unchanged.
- A new `UICatalog` entry and a headless route state for the local view; a
  Release screenshot after a descent shows a visible explored strip, recorded
  with `goalq.py visual`.

## Result

Written at delivery.

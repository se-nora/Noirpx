---
id: streamed-world-map-explored-visible
title: The whole-world map view shows the explored area around the markers
status: planning
priority: 20
complexity: 3
track: noita
depends: [streamed-map-local-view]
blocked-by: []
areas: [hud]
runner: claude
---

## Why

In the whole-world view of the streamed map, the explored area after a short descent is
about as small as the spawn and character markers, which cover it. The view then shows two
markers and no explored terrain. PLAN.md pillar 6 (readable presentation).

## Scope

- `Sources/GamePresentation/StreamedWorldMapOverlay.swift`: keep the explored area visible
  in the whole-world view, for example with a minimum drawn size or outlined markers.
- Non-goals: the local view, the retained data model, the Cave Run map.

## Acceptance

- Test: at the landscape and portrait catalog sizes, a 32 x 20 block explored area around
  the spawn leaves explored pixels that no marker covers.
- Test: the display item count stays at or below 33,000.
- A Release screenshot of the whole-world view after a short descent shows explored
  terrain.

## Result

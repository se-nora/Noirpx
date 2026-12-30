---
id: streamed-world-map-explored-visible
title: The whole-world map view shows the explored area around the markers
status: todo
priority: 20
complexity: 3
epic: interface
depends: [streamed-map-local-view]
blocked-by: []
areas: [hud]
runner: claude
refinement-costs: 4.65
refinement-costs-architect: 1.38
refinement-costs-manager: 3.27
---

## Why

In the whole-world view of the streamed map, the explored area after a short descent is
only a few pixels, and the solid 5x5 spawn and character markers (7x7 with the outline)
cover all of it. The player sees two markers and no explored terrain. PLAN.md pillar 6
(readable presentation).

## Scope

- `Sources/GamePresentation/StreamedWorldMapOverlay.swift`, whole-world view only: both
  markers become hollow square rings, one drawn cell thick, centred on the drawn cell that
  holds the position, with no fill and no black outline. The character ring is 9 x 9 drawn
  cells, the spawn ring 11 x 11, so markers on one block stay concentric and both show.
- Sizes are in drawn cells, not pixels. At a world edge a ring is cropped to the map
  rect, not shifted.
- World-view legend: same labels and layout; Spawn and You swatches are 8 x 8 outlines in
  the marker colours, Explored stays solid. Explored cells are drawn exactly as now.
- Choose ring or solid markers by the view actually drawn (`view` is ignored when there
  is no toggle).
- `Sources/HUDRender/UICatalog.swift` and `Sources/HUDRender/main.swift`: add a
  `streamed-map-wide` catalog picture, the world view with a wide explored area under both
  rings.
- `Tests/GamePresentationTests/StreamedWorldMapTests.swift` and the catalog tests: update
  the assertions that assume solid 5 x 5 markers.
- `docs/interfaces/hud.md` (streamed map section) and the header comment of
  `scripts/headless-states/streamed-map.script`.
- Risk: the orange spawn ring has almost no luminance contrast against the explored tan
  and reads by hue only. If it cannot be told apart in the wide picture, corner brackets
  with a dark edge are an allowed replacement as long as the acceptance below holds.
- Non-goals: the local view, the retained data model, the Cave Run map, minimum drawn
  size or dilation of explored cells (overstates what was explored).
- No showcase scenario: scenario captures do not draw the map. Say so in `## Result`.

## Acceptance

Tests rasterize the display items in draw order, at the catalog sizes (895 x 511 and
235 x 511), with and without touch controls. The explored area is built from literal view
sizes in blocks: 32 x 20, 27 x 15, 15 x 32 and 12 x 27, each centred on the character's
block, moved down where it would pass the world top; a descent is the union of that view
over every block row from the spawn to the character. The spawn is (8192, -72).

- With the character at the spawn, every explored map pixel keeps the explored colour for
  the 32 x 20 and 27 x 15 views.
- For all four views, with the character at the spawn and after straight descents of 5,
  18, 40 and 200 blocks, at least 60% of explored map pixels keep the explored colour
  (the current code keeps 0% for the 32 x 20 landscape case at 0 and 18 blocks).
- No marker covers a drawn cell within 3 cells of its own position, also at 3000 x 2500.
- With both markers on one block, neither ring overwrites a pixel of the other. At all
  four world corners each ring stays inside the map rect, visible and centred on the true
  cell.
- After a 2,000-block descent, at most 3 drawn rows between spawn and character show no
  explored pixel.
- The display item count stays at or below 33,000 on the full and checkerboard maps.
  Local-view display items are unchanged.
- The world-view legend shows Explored solid, Spawn and You hollow in their marker colours.
- A Release `scripts/noirpx-headless goto streamed-map` capture shows the explored patch
  inside both rings, and the `streamed-map-wide` catalog picture shows both rings readable
  over explored terrain.

## Result

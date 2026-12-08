---
id: world-streaming-run-hud-map
title: Depth HUD and world map for the streamed run
status: planning
priority: 41
complexity: 6
track: noita
depends: [world-streaming-host-integration]
blocked-by: []
areas: [hud, ui]
runner: claude
---

## Why
In the streamed run the HUD shows neutral Cave Run values and no world map is
created (a full-resolution 16,384 × 32,768 map would take about 36 MiB), so a
player cannot tell how deep they are or where they started in a world this
large.

## Scope
Add a depth readout (depth = -1 - y; the bundle's `worldSpawnY` is -1) to the
HUD for a streamed run, and an explored-world map for the 16,384 × 32,768
world with a spawn marker and the explored cells displayed, sized to a bounded
memory budget (for example coarser blocks than Cave Run's 4 × 4, or a
tile-sparse map that allocates only visited areas). The map reads published
bundles only and never mutates the world. Cave Run's HUD and map stay as they
are. Out of scope: health and vitals, fast travel, persistence of explored
state across runs.

## Acceptance
- The depth readout equals -1 - the character's y over a scripted descent, and
  is absent or unchanged in Cave Run.
- The map shows the spawn marker at the start cell and the explored region
  after a scripted walk; memory stays under a stated cap, measured.
- The map handles negative y and the world's edges without a crash or wrong
  marker (tests at the top row, the bottom row and both side edges).
- Release screenshots of the HUD at depth and of the open map, recorded with
  `goalq.py visual`.

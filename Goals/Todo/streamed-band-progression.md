---
id: streamed-band-progression
title: Count reaching the next biome as completing a level
status: todo
priority: 20
complexity: 4
runner: claude
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [sim-rules, persistence-core, hud]
---

## Why
world-continuous-descent asked that level completion mean reaching the next biome. Its first slice shows the biome name but records no level.

## Scope
Level = deepest biome band reached + 1, in the streamed death summary and session best, plus a one-time line when a band is first entered. Cave Run is unchanged.

## Acceptance
- The streamed death summary and session best record level as deepest band reached + 1.
- A test shows the biome-entry line exactly once per band, including after save and load.
- Cave Run summary tests pass unchanged.

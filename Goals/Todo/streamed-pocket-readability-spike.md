---
id: streamed-pocket-readability-spike
title: Find how a player can see a band's pockets in the running game
status: todo
priority: 26
complexity: 5
track: noita
depends: [streamed-band-pocket-density]
blocked-by: []
areas: [rendering, worldgen]
runner: claude
---

## Why

PLAN.md pillar 4 wants distinct biomes on a vertical descent. The pockets now
exist at every gallery start, but in the running app bands 2, 4 and 7 are
practically invisible and 0, 3 and 5 are dim: `pocketClearance` keeps every
pocket at least 24 cells of rock away from the carved paths, and only the cave
around the player is lit.

## Scope

Compare the shipping look with three options: a smaller clearance so pockets
touch gallery walls, a higher ambient light, and a faint minimum brightness for
pocket materials. Ship nothing: the project owner chooses, because ambient light
changes every scene. `streamed-biome-ambient-light` adds per-band color and
should wait for this answer.

## Acceptance

- `docs/comparisons/streamed-pocket-readability-spike/index.html` shows all
  eight galleries at seed 1 for every option against the shipping look, with
  `overview*.png` stills beside it (see AGENTS.md, "Spike comparison pages").
- It gives a measured pocket-to-rock contrast per band and option.
- Every clearance option reports its acting-cell budget figures.
- The Result ends with one question for the owner.

## Result

Written at delivery.

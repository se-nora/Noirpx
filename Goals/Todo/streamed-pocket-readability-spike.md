---
id: streamed-pocket-readability-spike
title: Find how a player can see a band's pockets in the running game
status: todo
priority: 26
complexity: 5
epic: world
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

The view shows 427 x 267 cells (`noita-view-width`), so fewer views along a gallery show their band's pockets. Share of
views at the floors 64, 10, 64, 64, 64, 64, 10 and 32 cells for bands 0 to 7, over 200 worlds of 38 views per band: 97,
73, 86, 86, 86, 86, 91 and 88 % (at the former 509 x 318: 100, 88, 98, 98, 98, 98, 98 and 98 %). In band 1, 5.1 % of the
views show no pocket at all.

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
- It reports, per option, the share of 427 x 267 views at those floors and band 1's share of views without a pocket.
- It counts the shipping look again first: the shares above were taken in terrain version 4, before the roomier caves.
- Every clearance option reports its acting-cell budget figures.
- The Result ends with one question for the owner.

## Result

Written at delivery.

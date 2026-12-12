---
id: streamed-descent-survivable-route
title: Keep the streamed run's main way down survivable
status: planning
priority: 17
complexity: 5
track: noita
depends: [streamed-run-vitals-core]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why
The streamed run uses Cave Run's fall damage: nothing up to 24 cells, then 1 HP
per 5 cells, on a base of 100 HP. The guide corridor is the streamed world's
main way down, and a free fall in it can kill: from depth 1,000 on seed 351 the
character falls 1,215 cells and dies (showcase `streamed-fall-death`). PLAN.md
wants a playable descent, not one that ends in the first shaft.

## Scope
First slice: measure the longest uninterrupted fall reachable from the spawn
pad along the guide corridor, per band. Then make the route survivable, either
by breaking up long falls in the world generator (ledges or liquid pools) or by
changing the fall rule of the streamed run.

Open question for refinement: which of the two. Changing damage numbers is a
product decision for the project owner; a generator change keeps Cave Run's
numbers. Settle it before or together with `streamed-run-vitals-host`, which
makes the death visible in the app.

## Acceptance
- A test reports the longest corridor fall per band for a fixed set of seeds and
  asserts that none of them is lethal at 100 HP.
- Cave Run goldens and behaviour are unchanged.

---
id: streamed-run-boss
title: Put a boss encounter in the streamed run
status: planning
priority: 18
complexity: 8
track: noita
depends: [creature-boss-encounters]
blocked-by: []
areas: [worldgen, streaming, entities, persistence-core]
runner: claude
---

## Why

The boss exists only in Cave Run level 8. A streamed descent through the same
biomes has no antagonist. PLAN.md pillar 4.

## Scope

A sealed arena in one streamed depth band, using `BossEncounter` and
`BossArena`, with the boss bar, a reward and the way down gated on the defeat.
The arena must survive chunk eviction and reload, and the encounter must be
saved in the NRSW format. Out of scope: a second boss and new attacks.

## Acceptance

- Generation tests over several seeds: the arena is reachable, sealed and
  independent of chunk load order.
- Digests are equal on one and several workers, and a suspended mid-fight run
  resumes with the same state.
- A showcase scenario shows the streamed arena and boss bar.

## Result

Not started.

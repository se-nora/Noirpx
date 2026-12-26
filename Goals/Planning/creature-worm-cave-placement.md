---
id: creature-worm-cave-placement
title: Place the segmented worms in generated worlds
status: planning
priority: 47
complexity: 6
track: noita
depends: [creature-roster-breadth]
blocked-by: []
areas: [entities, worldgen, streaming]
runner: claude
---

## Why
smallworm and largeworm exist in the catalog but no generated world places them, so players never meet a tunnelling creature.

## Scope
Roster both worms in chosen biomes for Cave Run and the streamed world. Resolve their detection radius (128 and 160) against the streamed safe distance of 50, and confirm streamed stepping and save of burrowers. No new species.

## Acceptance
- A fixed-seed test places each worm in its stated biomes in both worlds.
- No planned worm can detect the player at a run start, shown by a test.
- A streamed run with a living worm saves and loads, and same-seed replays match.
- docs/interfaces/creatures.md is updated and a showcase shows a worm tunnelling in generated terrain.

---
id: overworld-surface-creatures
title: Put creatures on the surface, a different set per region
status: todo
priority: 49
complexity: 5
track: noita
depends: [overworld-surface-regions, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming, entities]
runner: claude
group: world-overworld-biomes
---

## Why

`world-surface-opening` plans no creature above the surface, so the overworld is empty. Creatures that suit each region
make the choice of direction matter in a fight as well.

## Scope

- The streamed spawn plan (`StreamedCreatureSpawn.swift`) takes its roster from the surface region instead of the band
  for sites in the open air or in the first 64 rows below the surface. The region table gets a roster of existing
  species:
  - Moss Downs: `scuttler`, `bounder`. Few of them, no shooters. It is where the player learns to move.
  - Cinder Barrens: `basher`, `emberwing`.
  - Brine Flats: `spitling`, `burstback`.
- Every creature in the open air is placed standing on the ground, `emberwing` included. Why: the `.flyer` mode still uses
  the ground stepper (`MovementStepperFactory.swift`), so a creature placed in mid-air dies at once.
- Slots per chunk, identities, the live cap, eviction, the killed record and the safe distance to the start
  (`StartExclusion`) stay as they are. Nothing new is saved.
- A species that a region's ground or basins would kill at once is not placed there. Use the site rules
  (`spawnRules`) that exist.
- If the spawn plan's output for the same cells changes the recorded streamed digests, re-record them and say why.
- One time-boxed streamed showcase scenario: a creature of a side region notices and attacks the character on the
  surface. Update `docs/interfaces/world-streaming.md` and `docs/interfaces/creatures.md`.
- Non-goals: new species or art, nests on the surface, packs, day and night behaviour, Cave Run.

## Acceptance

Committed tests cover only the five daily seeds (`DailyWorld.seeds`), because generating worlds is slow; trying more
seeds while developing is fine. The daily seeds change every day, so creatures in every region must never be a matter
of luck. The test asks for at least 10 planned creatures in each side region and 5 in Moss Downs, and may stop
counting there. Put the smallest count in `## Result`. If it is below that, widen the site search. A seed that fails
shows a defect in the generator or in what the test assumes: fix that, never pin or swap a seed.

- [ ] On every daily seed each side region has at least 10 planned surface creatures and Moss Downs at least 5, all from the
  region's own roster.
- [ ] No creature is planned inside ground, in a basin, without ground under it or within the safe distance of the
  start.
- [ ] The plan for a chunk is the same in any load order and with any worker count.
- [ ] Plans for chunks that lie wholly more than 64 rows below the surface are unchanged.
- [ ] Planned creatures survive 300 ticks when no player is near, in every region.
- [ ] A killed surface creature stays dead after its chunk is left and entered again. Pacifist runs have none, and a
  paused run does not move them.
- [ ] Two runs with the same seed and inputs on the surface give the same digest at every tick.
- [ ] The showcase MP4 is rendered, opened and described.

## Result

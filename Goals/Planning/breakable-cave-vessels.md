---
id: breakable-cave-vessels
title: Caves hold breakable vessels filled with oil, water or gunpowder
status: planning
priority: 44
track: noita
depends: [boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, sandbox-scenarios]
runner: claude
complexity: 6
---

## Why

Caves already hold loose pockets of liquid and powder, but nothing the player can
see, aim at and break to drop its contents on an enemy. Such props are a core part
of Noita-like play (PLAN.md, Living material world and Hostile caves).

## Scope

- Cave generation places a few small vessels, a shell of static cells around oil,
  water or gunpowder, in open cave space.
- Breaking the shell releases the contents through the existing material rules.
- Placement is seeded and capped, stays away from the spawn area, fire and lava,
  and never blocks a passage.
- The gunpowder vessel is this game's explosive barrel.
- Overlap: `world-biome-hazards` also lists an explosive barrel (Collapsed Mine)
  and leaves its behaviour to other goals. Refinement settles which goal owns the
  barrel, so it is not built twice.

Out of scope: rigid bodies, kicking or rolling vessels (a follow-up once bodies
exist in real runs); new materials or reactions; loot inside vessels.

Open for refinement:
- shell material. Wood is the natural pick: it burns and has hardness 35. Glass
  has hardness 200, which may be too hard for today's blasts;
- which starting or common attacks must open it, measured rather than assumed;
- shape, size and count per level;
- whether the streamed world gets them in this goal or a follow-up.

## Acceptance

- [ ] For the five daily seeds, each generated level holds at least one vessel and
      no more than the cap, at the same positions on regeneration.
- [ ] An untouched vessel keeps all its contents inside for 600 ticks.
- [ ] A blast on the shell opens it and the contents leave it.
- [ ] At least one attack available early in a run opens it.
- [ ] Fire reaching a broken gunpowder vessel ignites the powder.
- [ ] No vessel overlaps the spawn area, and existing walkability tests pass.
- [ ] A broken vessel stays broken after save and load.
- [ ] The worldgen or rules version is bumped as the digest change requires.
- [ ] A showcase scenario breaks an oil vessel and ignites the spill; its
      fingerprint is committed.

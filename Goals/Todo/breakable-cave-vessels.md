---
id: breakable-cave-vessels
title: Caves hold breakable wooden vessels filled with oil or water
status: todo
priority: 44
epic: world
depends: [boss-arena-daily-seeds, world-biome-hazards]
blocked-by: []
areas: [worldgen, sandbox-scenarios]
runner: claude
complexity: 5
refinement-costs: 7.39
refinement-costs-architect: 1.85
refinement-costs-manager: 4.80
refinement-costs-po: 0.74
---

## Why

Caves already hold loose pockets of liquid, but nothing the player can see, aim
at and break to drop its contents on an enemy. Such props are a core part of
Noita-like play (PLAN.md, Living material world and Hostile caves).

## Scope

- Cave Run generation places closed vessels standing on flat rock in open cave
  space: a shell of existing wood, one cell thick with the corners filled, around
  oil or water. Starting shape: 7 wide by 6 high outside, 5x4 inside; at most one
  oil and one water vessel per biome band. Shrink the shape before relaxing a
  clearance if some daily seed or level has no room.
- No new material, reaction or simulation rule: spells, blasts, fire and acid
  open the shell through the existing rules.
- Placement is the last grid pass of `CaveWorldGenerator` (after hazards, support
  removal, the boss arena and lava containment), so that no later pass breaches,
  deletes or petrifies a vessel. Reuse the seeded placement, exclusion, lava and
  route checks that `world-biome-hazards` delivers; add a "stands on the floor in
  empty space" mount with the 7x16 body route check.
- Keep out of carved passages, shafts, vaults, structures, hazards and the arena;
  more than 12 cells from spawn and goal; away from dangerous materials, ice,
  anything lava or fire can reach, and loose material overhead.
- Vessels get their own list on `CaveWorld`, not new hazard kinds: they appear in
  every biome, and some levels must have no hazards.
- The gunpowder barrel belongs to `world-biome-hazards`; vessels never hold
  gunpowder. Check whether a firebolt sets off the delivered barrel and say so in
  `## Result`; if it does not, name a follow-up there instead of widening this
  goal.

Out of scope: rigid bodies, kicking, rolling or falling vessels (a vessel stays
in place when the rock under it is destroyed); loot inside vessels; the streamed
world (`breakable-cave-vessels-streamed`); digging input
(`character-dig-input`).

## Acceptance

World tests use only the daily seeds (`DailyWorld.seeds`).

- [ ] Every daily seed and level has 1 to 6 vessels, at the same positions and
      with the same contents on regeneration, and both oil and water vessels
      occur across the daily seeds.
- [ ] In the finished world every vessel is intact: closed wood shell, one liquid
      inside, rock beneath.
- [ ] No vessel overlaps an excluded region or breaks a clearance in Scope, and
      each borders open space a 7x16 body can reach from the spawn.
- [ ] The 7x16 body can still get from spawn to goal, and generating without the
      vessel pass changes only vessel cells.
- [ ] In a simulation without creatures, an untouched vessel keeps its shell and
      all its contents for 600 ticks.
- [ ] A firebolt, an acid_spray (both in the starting spell pool) and the blast of
      a `bomb` spell each open a vessel, and liquid leaves it.
- [ ] `## Result` records what waterjet, ice_shard and steam_cloud do to a shell,
      and so which starting wands cannot open a vessel.
- [ ] A firebolt on an oil vessel ignites the oil.
- [ ] A broken vessel is still broken after save and load.
- [ ] `digestVersion` is bumped; `rulesVersion` and the streamed `terrainVersion`
      are unchanged.
- [ ] A showcase scenario breaks an oil vessel and ignites the spill, then breaks
      a water vessel; its fingerprint is committed.
- [ ] A rendered cave frame in the evidence shows an oil and a water vessel, shell
      and contents distinguishable from each other and from natural terrain and
      wood.
- [ ] Existing walkability, structure, arena and hazard tests pass without being
      weakened.
